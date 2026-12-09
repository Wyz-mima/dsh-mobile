import SwiftUI
import Foundation

/// 日历日程中心界面：概览、日期切换、搜索、冲突高亮、演示/真实数据切换
struct CalendarAgendaView: View {

    @StateObject private var core = CalendarAgendaCore()

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    statusCard
                    overviewSection
                    dateSection
                    searchField
                    conflictSection
                    timelineSection
                }
                .padding(16)
            }
            .navigationTitle("日历日程中心")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Menu {
                        Button {
                            Task { await core.useRealData() }
                        } label: {
                            Label("读取系统日历", systemImage: "calendar")
                        }
                        Button {
                            core.useDemoMode()
                        } label: {
                            Label("使用演示数据", systemImage: "sparkles")
                        }
                        Button {
                            Task { await core.prepare() }
                        } label: {
                            Label("刷新", systemImage: "arrow.clockwise")
                        }
                    } label: {
                        Image(systemName: "ellipsis.circle")
                    }
                }
            }
            .onAppear {
                Task { await core.prepare() }
            }
        }
    }

    // MARK: - 状态卡片

    @ViewBuilder
    private var statusCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Label(core.isDemoMode ? "演示模式" : "系统日历",
                      systemImage: core.isDemoMode ? "sparkles" : "calendar")
                    .font(.headline)
                Spacer()
                Text(core.authState.label)
                    .font(.caption)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(Color.secondary.opacity(0.15))
                    .cornerRadius(8)
            }

            Text(core.isDemoMode
                ? "当前展示演示日程，其中含一条刻意制造的重叠日程，用于演示冲突检测。"
                : "已连接系统日历，数据来自本机日历应用。")
                .font(.caption)
                .foregroundStyle(.secondary)

            if core.isLoading {
                ProgressView()
                    .scaleEffect(0.8)
            }

            if let reason = core.demoReason {
                Text(reason)
                    .font(.caption)
                    .foregroundStyle(.orange)
                HStack(spacing: 12) {
                    Button("重新授权") {
                        Task { await core.useRealData() }
                    }
                    Button("继续使用演示数据") {
                        core.useDemoMode()
                    }
                }
                .buttonStyle(.bordered)
            }

            if let message = core.lastErrorMessage {
                Text(message)
                    .font(.caption)
                    .foregroundStyle(.red)
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(uiColor: .secondarySystemBackground))
        .cornerRadius(14)
    }

    // MARK: - 今日 / 明日概览

    private var overviewSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("今日 / 明日概览")
                .font(.headline)
            HStack(spacing: 12) {
                overviewCard(title: "今天", events: core.todayEvents)
                overviewCard(title: "明天", events: core.tomorrowEvents)
            }
        }
    }

    private func overviewCard(title: String, events: [CalAgendaEvent]) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title)
                .font(.subheadline)
                .fontWeight(.semibold)
            if events.isEmpty {
                Text("暂无日程")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            } else {
                ForEach(Array(events.prefix(3))) { event in
                    HStack(alignment: .top, spacing: 6) {
                        Text(event.isAllDay ? "全天" : CalendarAgendaCore.timeText(event.startDate))
                            .font(.caption2)
                            .monospacedDigit()
                        Text(event.title)
                            .font(.caption)
                            .lineLimit(1)
                    }
                }
                if events.count > 3 {
                    Text("还有 \(events.count - 3) 项")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, minHeight: 90, alignment: .topLeading)
        .background(Color(uiColor: .secondarySystemBackground))
        .cornerRadius(12)
    }

    // MARK: - 日期切换

    private var dateSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("日程日期")
                .font(.headline)
            HStack {
                Button {
                    core.moveDay(-1)
                } label: {
                    Image(systemName: "chevron.left")
                }
                Spacer()
                VStack(spacing: 2) {
                    Text(CalendarAgendaCore.relativeLabel(core.selectedDate))
                        .font(.subheadline)
                        .fontWeight(.semibold)
                    Text(CalendarAgendaCore.dayTitle(core.selectedDate))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Button {
                    core.moveDay(1)
                } label: {
                    Image(systemName: "chevron.right")
                }
            }
            Button("回到今天") {
                core.selectedDate = Date()
            }
            .buttonStyle(.bordered)

            DatePicker("选择日期", selection: $core.selectedDate, displayedComponents: .date)
                .datePickerStyle(.compact)
        }
    }

    // MARK: - 搜索

    private var searchField: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass")
                .foregroundStyle(.secondary)
            TextField("搜索日程标题、地点或备注", text: $core.searchText)
                .textFieldStyle(.roundedBorder)
            if !core.searchText.isEmpty {
                Button("清除") {
                    core.searchText = ""
                }
                .buttonStyle(.borderless)
            }
        }
    }

    // MARK: - 冲突提示

    @ViewBuilder
    private var conflictSection: some View {
        if core.conflicts.isEmpty {
            EmptyView()
        } else {
            VStack(alignment: .leading, spacing: 8) {
                Label("检测到 \(core.conflicts.count) 处时间冲突",
                      systemImage: "exclamationmark.triangle.fill")
                    .font(.subheadline)
                    .foregroundStyle(.orange)
                ForEach(core.conflicts) { conflict in
                    Text("• \(conflict.summary)")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color.orange.opacity(0.10))
            .cornerRadius(12)
        }
    }

    // MARK: - 按日时间线

    private var timelineSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("按日时间线（未来 7 天）")
                .font(.headline)

            if core.timelineGroups.isEmpty {
                VStack(spacing: 8) {
                    Image(systemName: "calendar.badge.clock")
                        .font(.title2)
                        .foregroundStyle(.secondary)
                    Text(core.searchText.isEmpty ? "这段时间暂无日程" : "没有匹配的日程")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 30)
            } else {
                ForEach(core.timelineGroups) { group in
                    VStack(alignment: .leading, spacing: 8) {
                        HStack {
                            Text(CalendarAgendaCore.relativeLabel(group.date))
                                .font(.subheadline)
                                .fontWeight(.semibold)
                            Text(CalendarAgendaCore.dayTitle(group.date))
                                .font(.caption)
                                .foregroundStyle(.secondary)
                            Spacer()
                            Text("\(group.events.count) 项")
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                        }
                        ForEach(group.events) { event in
                            eventRow(event)
                        }
                    }
                }
            }
        }
    }

    private func eventRow(_ event: CalAgendaEvent) -> some View {
        let conflicted = core.conflictingEventIDs.contains(event.id)
        return HStack(alignment: .top, spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                if event.isAllDay {
                    Text("全天")
                        .font(.caption2)
                        .fontWeight(.semibold)
                } else {
                    Text(CalendarAgendaCore.timeText(event.startDate))
                        .font(.caption2)
                        .fontWeight(.semibold)
                        .monospacedDigit()
                    Text(CalendarAgendaCore.timeText(event.endDate))
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                }
            }
            .frame(width: 46, alignment: .leading)

            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 6) {
                    Text(event.title)
                        .font(.subheadline)
                        .fontWeight(.semibold)
                    if conflicted {
                        Text("冲突")
                            .font(.caption2)
                            .fontWeight(.bold)
                            .foregroundStyle(.white)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(Color.red)
                            .cornerRadius(6)
                    }
                }
                Text(event.calendarTitle)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                if let location = event.location, !location.isEmpty {
                    Label(location, systemImage: "mappin.circle")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }
            Spacer(minLength: 0)
        }
        .padding(10)
        .background(conflicted
            ? Color.red.opacity(0.08)
            : Color(uiColor: .secondarySystemBackground))
        .overlay(
            RoundedRectangle(cornerRadius: 10)
                .stroke(conflicted ? Color.red.opacity(0.6) : Color.clear,
                        lineWidth: conflicted ? 1.5 : 0)
        )
        .cornerRadius(10)
    }
}

struct CalendarAgendaView_Previews: PreviewProvider {
    static var previews: some View {
        CalendarAgendaView()
    }
}
