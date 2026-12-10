import SwiftUI

// MARK: - 主视图（无参构造）

struct ReadingView: View {
    @StateObject private var core = ReadingCore()
    @State private var selectedTab = 0
    @State private var showingAddBook = false
    @State private var editingBook: ReadBook?
    @State private var loggingBook: ReadBook?
    @State private var noteBook: ReadBook?
    @State private var showingGoalEdit = false

    var body: some View {
        NavigationStack {
            TabView(selection: $selectedTab) {
                BookShelfView(core: core,
                              onAdd: { showingAddBook = true },
                              onEdit: { editingBook = $0 },
                              onLog: { loggingBook = $0 },
                              onNote: { noteBook = $0 })
                    .tabItem { Label("书架", systemImage: "books.vertical") }
                    .tag(0)

                StatisticsView(core: core)
                    .tabItem { Label("统计", systemImage: "chart.bar") }
                    .tag(1)

                GoalView(core: core, onEdit: { showingGoalEdit = true })
                    .tabItem { Label("目标", systemImage: "target") }
                    .tag(2)
            }
            .navigationTitle(tabTitle)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    if selectedTab == 0 {
                        Button { showingAddBook = true } label: {
                            Image(systemName: "plus.circle.fill")
                        }
                    }
                }
            }
        }
        .sheet(isPresented: $showingAddBook) {
            BookEditSheet(core: core, book: nil)
        }
        .sheet(item: $editingBook) { book in
            BookEditSheet(core: core, book: book)
        }
        .sheet(item: $loggingBook) { book in
            LogReadingSheet(core: core, book: book)
        }
        .sheet(item: $noteBook) { book in
            NotesSheet(core: core, book: book)
        }
        .sheet(isPresented: $showingGoalEdit) {
            GoalEditSheet(core: core)
        }
    }

    private var tabTitle: String {
        switch selectedTab {
        case 1: return "阅读统计"
        case 2: return "阅读目标"
        default: return "我的书架"
        }
    }
}

// MARK: - 书架页

private struct BookShelfView: View {
    @ObservedObject var core: ReadingCore
    var onAdd: () -> Void
    var onEdit: (ReadBook) -> Void
    var onLog: (ReadBook) -> Void
    var onNote: (ReadBook) -> Void

    @State private var filter: BookStatus? = nil

    var body: some View {
        VStack(spacing: 10) {
            Picker("状态筛选", selection: $filter) {
                Text("全部").tag(nil as BookStatus?)
                ForEach(BookStatus.allCases, id: \.self) { status in
                    Text(status.displayName).tag(status as BookStatus?)
                }
            }
            .pickerStyle(.segmented)
            .padding(.horizontal)

            ScrollView {
                LazyVStack(spacing: 14) {
                    ForEach(filteredBooks) { book in
                        BookRowView(book: book,
                                    onEdit: { onEdit(book) },
                                    onLog: { onLog(book) },
                                    onNote: { onNote(book) })
                    }
                    if filteredBooks.isEmpty {
                        Text("这里还没有书，点右上角 + 添加吧")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                            .padding(.top, 60)
                    }
                }
                .padding()
            }
        }
    }

    private var filteredBooks: [ReadBook] {
        guard let filter = filter else { return core.books }
        return core.books.filter { $0.status == filter }
    }
}

private struct BookRowView: View {
    let book: ReadBook
    var onEdit: () -> Void
    var onLog: () -> Void
    var onNote: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .top, spacing: 12) {
                RoundedRectangle(cornerRadius: 8)
                    .fill(Color(hexColor: book.coverHex))
                    .frame(width: 52, height: 70)
                    .overlay {
                        Text(book.title)
                            .font(.caption2.bold())
                            .foregroundStyle(.white)
                            .multilineTextAlignment(.center)
                            .lineLimit(3)
                            .padding(4)
                    }

                VStack(alignment: .leading, spacing: 5) {
                    Text(book.title.isEmpty ? "未命名" : book.title)
                        .font(.headline)
                        .lineLimit(1)
                    Text(book.author.isEmpty ? "佚名" : book.author)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    HStack(spacing: 6) {
                        Text(book.status.displayName)
                            .font(.caption2.weight(.semibold))
                            .padding(.horizontal, 8)
                            .padding(.vertical, 3)
                            .background(Color(hexColor: book.coverHex).opacity(0.18))
                            .clipShape(Capsule())
                        Text(book.category)
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                        if book.rating > 0 {
                            Text(String(repeating: "★", count: book.rating))
                                .font(.caption2)
                                .foregroundStyle(.orange)
                        }
                    }
                }
                Spacer(minLength: 0)
            }

            VStack(alignment: .leading, spacing: 4) {
                GeometryReader { geo in
                    ZStack(alignment: .leading) {
                        Capsule().fill(Color(.systemGray5))
                        Capsule().fill(Color(hexColor: book.coverHex))
                            .frame(width: geo.size.width * CGFloat(book.progress))
                    }
                }
                .frame(height: 6)
                HStack {
                    Text("已读 \(book.currentPage) / \(book.totalPages) 页")
                    Spacer()
                    Text("\(book.progressPercent)%")
                }
                .font(.caption2)
                .foregroundStyle(.secondary)
            }

            HStack(spacing: 10) {
                Button { onLog() } label: {
                    Label("记录", systemImage: "plus.circle")
                }
                Button { onNote() } label: {
                    Label("笔记", systemImage: "note.text")
                }
                Button { onEdit() } label: {
                    Label("编辑", systemImage: "pencil")
                }
            }
            .font(.caption)
            .buttonStyle(.bordered)
            .buttonBorderShape(.capsule)
        }
        .padding(14)
        .background(
            RoundedRectangle(cornerRadius: 16)
                .fill(Color(.secondarySystemBackground))
        )
    }
}

// MARK: - 统计页

private struct StatisticsView: View {
    @ObservedObject var core: ReadingCore

    var body: some View {
        ScrollView {
            VStack(spacing: 18) {
                HStack(spacing: 10) {
                    StatCard(title: "累计页数", value: "\(core.totalPagesRead)", systemImage: "book.pages", tint: .blue)
                    StatCard(title: "连续天数", value: "\(core.streakDays)", systemImage: "flame.fill", tint: .orange)
                    StatCard(title: "本月读完", value: "\(core.finishedThisMonth)", systemImage: "checkmark.seal.fill", tint: .green)
                }

                chartCard
                categoryCard
                averageCard
            }
            .padding()
        }
    }

    private var chartData: [DailyPages] { core.last30Days }

    private var chartMax: CGFloat {
        CGFloat(max(1, chartData.map { $0.pages }.max() ?? 0))
    }

    private func barHeight(_ pages: Int) -> CGFloat {
        pages > 0 ? max(5, CGFloat(pages) / chartMax * 110) : 3
    }

    private func dayLabel(_ date: Date) -> String {
        "\(Calendar.current.component(.day, from: date))"
    }

    private var chartCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("近 30 日阅读页数")
                .font(.headline)
            HStack(alignment: .bottom, spacing: 2) {
                ForEach(chartData) { day in
                    VStack(spacing: 3) {
                        RoundedRectangle(cornerRadius: 2)
                            .fill(day.pages > 0 ? Color.accentColor : Color(.systemGray4))
                            .frame(height: barHeight(day.pages))
                        Text(dayLabel(day.date))
                            .font(.system(size: 7))
                            .foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity)
                }
            }
            .frame(height: 140)
        }
        .cardStyle
    }

    private var categoryCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("分类占比")
                .font(.headline)
            if core.categoryShares.isEmpty {
                Text("暂无书籍")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            } else {
                ForEach(core.categoryShares) { item in
                    CategoryRow(item: item)
                }
            }
        }
        .cardStyle
    }

    private var averageCard: some View {
        HStack {
            VStack(alignment: .leading, spacing: 4) {
                Text("近 7 日日均")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Text(String(format: "%.1f 页", core.recentDailyAverage))
                    .font(.title3.bold())
            }
            Spacer()
            VStack(alignment: .trailing, spacing: 4) {
                Text("今日阅读")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Text("\(core.pages(inLastDays: 1)) 页")
                    .font(.title3.bold())
            }
        }
        .cardStyle
    }
}

private struct StatCard: View {
    let title: String
    let value: String
    let systemImage: String
    let tint: Color

    var body: some View {
        VStack(spacing: 6) {
            Image(systemName: systemImage)
                .font(.title3)
                .foregroundStyle(tint)
            Text(value)
                .font(.title2.bold())
                .lineLimit(1)
                .minimumScaleFactor(0.7)
            Text(title)
                .font(.caption2)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 14)
        .background(
            RoundedRectangle(cornerRadius: 14)
                .fill(Color(.secondarySystemBackground))
        )
    }
}

private struct CategoryRow: View {
    let item: CategoryShare

    private let palette: [Color] = [.blue, .orange, .green, .purple, .pink, .teal]

    private var color: Color {
        let sum = item.name.unicodeScalars.reduce(0) { $0 + Int($1.value) }
        return palette[sum % palette.count]
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack {
                Circle().fill(color).frame(width: 8, height: 8)
                Text(item.name).font(.subheadline)
                Spacer()
                Text("\(item.count) 本 · \(Int((item.ratio * 100).rounded()))%")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Capsule().fill(Color(.systemGray5))
                    Capsule().fill(color)
                        .frame(width: geo.size.width * CGFloat(item.ratio))
                }
            }
            .frame(height: 5)
        }
    }
}

// MARK: - 目标页

private struct GoalView: View {
    @ObservedObject var core: ReadingCore
    var onEdit: () -> Void

    var body: some View {
        ScrollView {
            VStack(spacing: 24) {
                progressRing
                VStack(spacing: 6) {
                    Text(goalSummary)
                        .font(.headline)
                    Text("本月已完成 \(core.goalCurrent) / \(core.goal.target) \(core.goal.kind.displayName)")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }

                Button { onEdit() } label: {
                    Label("调整月度目标", systemImage: "target")
                }
                .buttonStyle(.borderedProminent)
                .buttonBorderShape(.capsule)

                LazyVGrid(columns: gridColumns, spacing: 14) {
                    StatCard(title: "本月读完", value: "\(core.finishedThisMonth)", systemImage: "books.vertical", tint: .green)
                    StatCard(title: "本月页数", value: "\(core.pagesThisMonth)", systemImage: "book.pages", tint: .blue)
                    StatCard(title: "连续天数", value: "\(core.streakDays)", systemImage: "flame.fill", tint: .orange)
                    StatCard(title: "日均页数", value: String(format: "%.1f", core.recentDailyAverage), systemImage: "calendar", tint: .purple)
                }

                estimateCard
            }
            .padding()
        }
    }

    private var estimateCard: some View {
        let readingBooks = core.books.filter { $0.status != .done }
        return VStack(alignment: .leading, spacing: 10) {
            Text("在读预计完成").font(.headline)
            if readingBooks.isEmpty {
                Text("暂无在读书籍").font(.subheadline).foregroundStyle(.secondary)
            } else {
                ForEach(readingBooks) { book in
                    HStack {
                        Text(book.title).font(.subheadline).lineLimit(1)
                        Spacer()
                        Text(estimateText(for: book))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
            }
        }
        .cardStyle
    }

    private func estimateText(for book: ReadBook) -> String {
        guard let date = core.estimatedFinishDate(for: book) else { return "暂无速度数据" }
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "zh_CN")
        formatter.dateFormat = "M月d日"
        return "预计 \(formatter.string(from: date)) 读完"
    }

    private var gridColumns: [GridItem] {
        [GridItem(.flexible()), GridItem(.flexible())]
    }

    private var goalSummary: String {
        core.goalProgress >= 1 ? "目标达成，继续加油！" : "坚持阅读，离目标更近一步"
    }

    private var progressRing: some View {
        ZStack {
            Circle()
                .stroke(Color(.systemGray5), lineWidth: 18)
            Path { path in
                let center = CGPoint(x: 110, y: 110)
                let end = Angle.degrees(-90 + 360 * core.goalProgress)
                path.addArc(center: center, radius: 92,
                            startAngle: .degrees(-90), endAngle: end, clockwise: false)
            }
            .stroke(Color.accentColor, style: StrokeStyle(lineWidth: 18, lineCap: .round))
            VStack(spacing: 4) {
                Text("\(Int((core.goalProgress * 100).rounded()))%")
                    .font(.system(size: 40, weight: .light, design: .rounded))
                Text("目标完成度")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .frame(width: 220, height: 220)
    }
}

// MARK: - 编辑书籍

private struct CoverOption: Identifiable {
    let hex: String
    let name: String
    var id: String { hex }
}

private struct BookEditSheet: View {
    @Environment(\.dismiss) private var dismiss
    @ObservedObject var core: ReadingCore
    let book: ReadBook?

    @State private var draft: ReadBook
    @State private var tagsText: String
    @State private var status: BookStatus

    private let coverOptions: [CoverOption] = [
        CoverOption(hex: "4A90E2", name: "海蓝"),
        CoverOption(hex: "F5A623", name: "暖橙"),
        CoverOption(hex: "7ED321", name: "青绿"),
        CoverOption(hex: "9013FE", name: "紫罗兰"),
        CoverOption(hex: "FF5E5B", name: "珊瑚红"),
        CoverOption(hex: "50E3C2", name: "薄荷")
    ]

    init(core: ReadingCore, book: ReadBook?) {
        self.core = core
        self.book = book
        _draft = State(initialValue: book ?? ReadBook())
        _tagsText = State(initialValue: (book?.tags ?? []).joined(separator: "，"))
        _status = State(initialValue: book?.status ?? .want)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("基本信息") {
                    TextField("书名", text: $draft.title)
                    TextField("作者", text: $draft.author)
                    Stepper("总页数：\(draft.totalPages)", value: $draft.totalPages, in: 1...5000)
                    Stepper("当前页：\(draft.currentPage)", value: $draft.currentPage, in: 0...draft.totalPages)
                    Picker("状态", selection: $status) {
                        ForEach(BookStatus.allCases, id: \.self) { item in
                            Text(item.displayName).tag(item)
                        }
                    }
                }

                Section("封面颜色") {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 52))], spacing: 12) {
                        ForEach(coverOptions) { option in
                            Button {
                                draft.coverHex = option.hex
                            } label: {
                                VStack(spacing: 4) {
                                    ZStack {
                                        RoundedRectangle(cornerRadius: 8)
                                            .fill(Color(hexColor: option.hex))
                                        if draft.coverHex == option.hex {
                                            Image(systemName: "checkmark")
                                                .foregroundStyle(.white)
                                        }
                                    }
                                    .frame(width: 44, height: 44)
                                    Text(option.name).font(.caption2).foregroundStyle(.secondary)
                                }
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }

                Section("评分与分类") {
                    HStack {
                        Text("评分")
                        Spacer()
                        ForEach(1...5, id: \.self) { star in
                            Button {
                                draft.rating = draft.rating == star ? 0 : star
                            } label: {
                                Image(systemName: star <= draft.rating ? "star.fill" : "star")
                                    .foregroundStyle(.orange)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    TextField("标签，用逗号分隔", text: $tagsText)
                }

                if book != nil {
                    Section("阅读笔记") {
                        TextField("摘录或感想", text: $draft.notes, axis: .vertical)
                            .lineLimit(3...6)
                    }
                    Section {
                        Button("删除这本书", role: .destructive) {
                            if let book = book { core.deleteBook(id: book.id) }
                            dismiss()
                        }
                    }
                }
            }
            .navigationTitle(book == nil ? "添加书籍" : "编辑书籍")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("保存") { save() }
                }
            }
        }
    }

    private func save() {
        draft.status = status
        draft.tags = tagsText.components(separatedBy: CharacterSet(charactersIn: ",，、 "))
            .filter { !$0.isEmpty }
        core.upsertBook(draft)
        dismiss()
    }
}

// MARK: - 记录阅读

private struct LogReadingSheet: View {
    @Environment(\.dismiss) private var dismiss
    @ObservedObject var core: ReadingCore
    let book: ReadBook

    @State private var pages: Int = 10
    @State private var date: Date = Date()

    var body: some View {
        NavigationStack {
            Form {
                Section("为《\(book.title)》记录") {
                    Stepper("阅读页数：\(pages)", value: $pages, in: 1...1000)
                    HStack {
                        ForEach([5, 10, 20, 30], id: \.self) { value in
                            Button("+\(value)") { pages = value }
                                .buttonStyle(.bordered)
                        }
                    }
                    DatePicker("日期", selection: $date, displayedComponents: .date)
                }

                Section("当前进度") {
                    HStack {
                        Text("记录后：\(min(book.totalPages, book.currentPage + pages)) / \(book.totalPages) 页")
                        Spacer()
                        Text("\(Int(min(1, Double(book.currentPage + pages) / Double(max(1, book.totalPages))) * 100))%")
                            .foregroundStyle(.secondary)
                    }
                    .font(.subheadline)
                }
            }
            .navigationTitle("记录阅读")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("保存") {
                        core.logReading(bookID: book.id, pages: pages, date: date)
                        dismiss()
                    }
                }
            }
        }
    }
}

// MARK: - 读书笔记

private struct NotesSheet: View {
    @Environment(\.dismiss) private var dismiss
    @ObservedObject var core: ReadingCore
    let book: ReadBook
    @State private var text: String

    init(core: ReadingCore, book: ReadBook) {
        self.core = core
        self.book = book
        _text = State(initialValue: book.notes)
    }

    var body: some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: 8) {
                Text("《\(book.title)》· 读书笔记")
                    .font(.headline)
                TextEditor(text: $text)
                    .frame(minHeight: 240)
                    .padding(8)
                    .background(
                        RoundedRectangle(cornerRadius: 12)
                            .fill(Color(.secondarySystemBackground))
                    )
                Spacer()
            }
            .padding()
            .navigationTitle("读书笔记")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("保存") {
                        core.setNotes(bookID: book.id, notes: text)
                        dismiss()
                    }
                }
            }
        }
    }
}

// MARK: - 目标编辑

private struct GoalEditSheet: View {
    @Environment(\.dismiss) private var dismiss
    @ObservedObject var core: ReadingCore
    @State private var kind: GoalKind
    @State private var target: Int

    init(core: ReadingCore) {
        self.core = core
        _kind = State(initialValue: core.goal.kind)
        _target = State(initialValue: core.goal.target)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("目标类型") {
                    Picker("类型", selection: $kind) {
                        ForEach(GoalKind.allCases, id: \.self) { item in
                            Text(item.displayName).tag(item)
                        }
                    }
                    .pickerStyle(.segmented)
                }
                Section("每月目标") {
                    Stepper("\(kind.displayName)目标：\(target)", value: $target, in: 1...1000)
                }
                Section {
                    Text("目标按自然月统计，下月会重新开始计数。")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            .navigationTitle("月度目标")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("保存") {
                        core.setGoal(kind: kind, target: target)
                        dismiss()
                    }
                }
            }
        }
    }
}

// MARK: - 样式与工具

private extension View {
    var cardStyle: some View {
        self
            .padding(16)
            .background(
                RoundedRectangle(cornerRadius: 16)
                    .fill(Color(.secondarySystemBackground))
            )
    }
}

private extension Color {
    init(hexColor: String) {
        let clean = hexColor.trimmingCharacters(in: CharacterSet.alphanumerics.inverted)
        var value: UInt64 = 0
        Scanner(string: clean).scanHexInt64(&value)
        let a, r, g, b: UInt64
        switch clean.count {
        case 3:
            a = 255
            r = (value >> 8) * 17
            g = ((value >> 4) & 0xF) * 17
            b = (value & 0xF) * 17
        case 6:
            a = 255
            r = (value >> 16) & 0xFF
            g = (value >> 8) & 0xFF
            b = value & 0xFF
        case 8:
            a = (value >> 24) & 0xFF
            r = (value >> 16) & 0xFF
            g = (value >> 8) & 0xFF
            b = value & 0xFF
        default:
            a = 255
            r = 0
            g = 0
            b = 0
        }
        self.init(.sRGB,
                  red: Double(r) / 255,
                  green: Double(g) / 255,
                  blue: Double(b) / 255,
                  opacity: Double(a) / 255)
    }
}
