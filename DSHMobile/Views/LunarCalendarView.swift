import SwiftUI

/// 农历节气日历主视图：月历网格 + 日期详情 + 节气列表 + 黄历卡片
struct LunarCalendarView: View {
    @StateObject private var store = LunarCalendarStore()

    private let weekdays = ["日", "一", "二", "三", "四", "五", "六"]

    var body: some View {
        TabView {
            NavigationStack { calendarTab }
                .tabItem { Label("日历", systemImage: "calendar") }
            NavigationStack { solarTermTab }
                .tabItem { Label("节气", systemImage: "leaf") }
            NavigationStack { almanacTab }
                .tabItem { Label("黄历", systemImage: "book.closed") }
        }
    }

    // MARK: - 日历页

    @MainActor private var calendarTab: some View {
        ScrollView {
            VStack(spacing: 16) {
                countdownCard
                monthHeader
                weekdayRow
                monthGrid
                Divider()
                detailCard
            }
            .padding()
        }
        .navigationTitle("农历日历")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button("今天") { store.goToday() }
            }
        }
    }

    /// 节日倒计时卡片
    private var countdownCard: some View {
        let next = LunarCalendarCore.nextFestival(from: Date())
        return VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                Image(systemName: "hourglass.circle.fill")
                    .foregroundStyle(.orange)
                Text("下一个传统节日")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            if let n = next {
                HStack(alignment: .firstTextBaseline, spacing: 10) {
                    Text(n.festival.name)
                        .font(.headline)
                    Text("还有 \(n.days) 天")
                        .font(.title2)
                        .bold()
                        .foregroundStyle(.red)
                }
                Text("公历 \(LunarCalendarCore.shortDate(n.date))　·　\(n.festival.note)")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            } else {
                Text("暂无可计算的节日")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
        }
        .padding()
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 14))
    }

    @MainActor private var monthHeader: some View {
        HStack {
            Button { store.shiftMonth(-1) } label: {
                Image(systemName: "chevron.left").font(.title3)
            }
            Spacer()
            VStack(spacing: 2) {
                Text(yearMonthText(store.displayedMonth))
                    .font(.title3)
                    .bold()
                Text("农历 \(LunarCalendarCore.ganZhiYear(gregorianYear(of: store.displayedMonth)))年")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            Button { store.shiftMonth(1) } label: {
                Image(systemName: "chevron.right").font(.title3)
            }
        }
    }

    private var weekdayRow: some View {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 4), count: 7), spacing: 4) {
            ForEach(Array(weekdays.enumerated()), id: \.offset) { _, title in
                Text(title)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity)
            }
        }
    }

    @MainActor private var monthGrid: some View {
        let cells = LunarCalendarCore.monthDates(for: store.displayedMonth)
        return LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 4), count: 7), spacing: 8) {
            ForEach(Array(cells.enumerated()), id: \.offset) { _, cell in
                if let date = cell {
                    dayCell(date)
                } else {
                    Color.clear.frame(height: 56)
                }
            }
        }
    }

    @MainActor private func dayCell(_ date: Date) -> some View {
        let info = LunarCalendarCore.dayInfo(for: date)
        let selected = LunarCalendarCore.gregorian.isDate(date, inSameDayAs: store.selectedDate)
        let isToday = LunarCalendarCore.gregorian.isDateInToday(date)
        let mark = info.festival?.name ?? info.solarTerm ?? info.lunarDayName
        return Button { store.select(date) } label: {
            VStack(spacing: 2) {
                Text("\(info.gregorianDay)")
                    .font(.system(size: 16, weight: selected ? .bold : .regular))
                    .foregroundStyle(selected ? .white : (isToday ? .red : .primary))
                Text(mark)
                    .font(.system(size: 10))
                    .lineLimit(1)
                    .foregroundStyle(selected ? .white.opacity(0.9) : .secondary)
                Circle()
                    .fill(selected ? .white : (info.solarTerm != nil || info.festival != nil ? .orange : .clear))
                    .frame(width: 4, height: 4)
            }
            .frame(maxWidth: .infinity, minHeight: 56)
            .background(
                RoundedRectangle(cornerRadius: 8)
                    .fill(selected ? Color.blue : Color.clear)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 8)
                    .stroke(isToday && !selected ? Color.red.opacity(0.6) : Color.clear, lineWidth: 1)
            )
        }
        .buttonStyle(.plain)
    }

    @MainActor private var detailCard: some View {
        let info = LunarCalendarCore.dayInfo(for: store.selectedDate)
        return VStack(alignment: .leading, spacing: 10) {
            Text("日期详情")
                .font(.headline)
            infoRow("公历", LunarCalendarCore.fullDate(info.date))
            infoRow("农历", "\(info.lunarYear)年 \(info.lunarMonthName)\(info.lunarDayName)\(info.isLeapMonth ? "（闰月）" : "")")
            infoRow("干支生肖", "\(info.ganZhiYear)年 · \(info.zodiac)")
            infoRow("节气", info.solarTerm ?? "无")
            infoRow("节日", info.festival?.name ?? "无")
            HStack(alignment: .top) {
                Text("宜")
                    .font(.caption)
                    .foregroundStyle(.green)
                    .frame(width: 56, alignment: .leading)
                Text("\(info.yi)（仅供参考）")
                    .font(.subheadline)
            }
            HStack(alignment: .top) {
                Text("忌")
                    .font(.caption)
                    .foregroundStyle(.red)
                    .frame(width: 56, alignment: .leading)
                Text("\(info.ji)（仅供参考）")
                    .font(.subheadline)
            }
            if let note = info.festival?.note {
                Text(note)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .padding()
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 14))
    }

    private func infoRow(_ title: String, _ value: String) -> some View {
        HStack(alignment: .firstTextBaseline) {
            Text(title)
                .font(.caption)
                .foregroundStyle(.secondary)
                .frame(width: 56, alignment: .leading)
            Text(value)
                .font(.subheadline)
            Spacer(minLength: 0)
        }
    }

    // MARK: - 节气列表页

    @MainActor private var solarTermTab: some View {
        let entries = LunarCalendarCore.solarTermsForYear(store.termYear)
        return ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    Text("查询年份")
                        .font(.subheadline)
                    Spacer()
                    Picker("年份", selection: $store.termYear) {
                        ForEach(1950...2050, id: \.self) { year in
                            Text("\(year)年").tag(year)
                        }
                    }
                    .pickerStyle(.menu)
                }
                Text("节气日期为天文近似值，可能与官方历书相差一天，仅供参考。")
                    .font(.caption)
                    .foregroundStyle(.secondary)

                ForEach(entries) { entry in
                    HStack(alignment: .top, spacing: 12) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(entry.term.name)
                                .font(.headline)
                            Text(LunarCalendarCore.shortDate(entry.date))
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        .frame(width: 76, alignment: .leading)
                        Divider()
                        VStack(alignment: .leading, spacing: 4) {
                            capsule(entry.term.season, color: .green)
                            Text(entry.term.phenology)
                                .font(.footnote)
                                .foregroundStyle(.secondary)
                        }
                        Spacer(minLength: 0)
                    }
                    .padding(.vertical, 6)
                }
            }
            .padding()
        }
        .navigationTitle("二十四节气")
        .navigationBarTitleDisplayMode(.inline)
    }

    // MARK: - 黄历卡片页

    @MainActor private var almanacTab: some View {
        let info = LunarCalendarCore.dayInfo(for: store.selectedDate)
        let text = LunarCalendarCore.almanacText(for: store.selectedDate)
        return ScrollView {
            VStack(spacing: 16) {
                almanacCard(info)
                ShareLink(item: Data(text.utf8)) {
                    Label("分享黄历卡片", systemImage: "square.and.arrow.up")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                Text("分享内容为纯文本黄历卡片。")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            .padding()
        }
        .navigationTitle("黄历卡片")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func almanacCard(_ info: LCDayInfo) -> some View {
        VStack(spacing: 14) {
            Text("今日黄历")
                .font(.title2)
                .bold()
            Text(LunarCalendarCore.fullDate(info.date))
                .font(.subheadline)
                .foregroundStyle(.secondary)
            Divider()
            HStack {
                VStack(spacing: 4) {
                    Text(info.ganZhiYear)
                        .font(.title3)
                        .bold()
                    Text("干支年").font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                VStack(spacing: 4) {
                    Text(info.zodiac)
                        .font(.title3)
                        .bold()
                    Text("生肖").font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                VStack(spacing: 4) {
                    Text(info.lunarMonthName + info.lunarDayName)
                        .font(.title3)
                        .bold()
                    Text("农历").font(.caption).foregroundStyle(.secondary)
                }
            }
            Divider()
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("宜").font(.headline).foregroundStyle(.green)
                    Text(info.yi).font(.subheadline)
                }
                Spacer()
                VStack(alignment: .leading, spacing: 4) {
                    Text("忌").font(.headline).foregroundStyle(.red)
                    Text(info.ji).font(.subheadline)
                }
            }
            HStack(spacing: 8) {
                if let term = info.solarTerm { capsule(term, color: .orange) }
                if let fest = info.festival { capsule(fest.name, color: .red) }
            }
            Text("宜忌内容仅供参考，不构成任何建议")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .padding(20)
        .background(
            LinearGradient(
                colors: [Color.orange.opacity(0.15), Color.red.opacity(0.08)],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            ),
            in: RoundedRectangle(cornerRadius: 18)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 18)
                .stroke(Color.orange.opacity(0.4), lineWidth: 1)
        )
    }

    private func capsule(_ text: String, color: Color) -> some View {
        Text(text)
            .font(.caption)
            .padding(.horizontal, 10)
            .padding(.vertical, 4)
            .background(color.opacity(0.15), in: Capsule())
            .foregroundStyle(color)
    }

    // MARK: - 小工具

    private func gregorianYear(of date: Date) -> Int {
        LunarCalendarCore.gregorian.component(.year, from: date)
    }

    private func yearMonthText(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.locale = Locale(identifier: "zh_CN")
        formatter.dateFormat = "yyyy年M月"
        return formatter.string(from: date)
    }
}

#Preview {
    LunarCalendarView()
}
