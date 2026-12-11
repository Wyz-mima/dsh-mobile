import SwiftUI

@MainActor
struct SQLDojoView: View {
    @StateObject private var core = SQLDojoCore()
    @State private var showHint = false
    @State private var showTables = false

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    challengePicker
                    promptCard
                    editorCard
                    actionRow
                    resultCard
                    if core.aiVisible { aiCard }
                    savedCard
                }
                .padding()
            }
            .navigationTitle("SQL 道场")
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("数据表") { showTables = true }
                }
            }
            .sheet(isPresented: $showTables) {
                SQLDojoTableBrowser(tables: core.tables)
            }
            .onChange(of: core.selectedChallengeID) { _, _ in
                showHint = false
            }
        }
    }

    private var challengePicker: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("练习闯关  \(core.completedIDs.count)/\(core.challenges.count)")
                .font(.headline)
            ProgressView(value: Double(core.completedIDs.count),
                         total: Double(max(1, core.challenges.count)))
            Picker("选择题目", selection: Binding(
                get: { core.selectedChallengeID },
                set: { core.selectChallenge($0) }
            )) {
                ForEach(core.challenges) { c in
                    Text(c.title).tag(c.id)
                }
            }
            .pickerStyle(.menu)
        }
        .padding()
        .background(RoundedRectangle(cornerRadius: 14).fill(Color(.secondarySystemBackground)))
    }

    private var promptCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Label("题目", systemImage: "target")
                    .font(.subheadline.bold())
                    .foregroundStyle(.blue)
                Spacer()
                if let c = core.currentChallenge, core.isCompleted(c.id) {
                    Label("已完成", systemImage: "checkmark.circle.fill")
                        .font(.caption)
                        .foregroundStyle(.green)
                }
            }
            Text(core.currentChallenge?.prompt ?? "")
                .font(.body)
            Text("数据表：\(core.currentChallenge?.table ?? "")")
                .font(.caption2)
                .foregroundStyle(.secondary)
            Button { showHint.toggle() } label: {
                Label(showHint ? "收起提示" : "显示提示", systemImage: "lightbulb")
                    .font(.caption)
            }
            if showHint, let c = core.currentChallenge {
                VStack(alignment: .leading, spacing: 6) {
                    Text(c.hint)
                        .font(.caption)
                        .foregroundStyle(.orange)
                    Button("填入示例答案") { core.sqlText = c.sampleAnswer }
                        .font(.caption)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding()
        .background(RoundedRectangle(cornerRadius: 14).fill(Color(.secondarySystemBackground)))
    }

    private var editorCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            Label("SQL 编辑器", systemImage: "chevron.left.forwardslash.chevron.right")
                .font(.subheadline.bold())
            TextEditor(text: Binding(
                get: { core.sqlText },
                set: { core.sqlText = $0 }
            ))
            .font(.system(.body, design: .monospaced))
            .frame(minHeight: 120)
            .padding(6)
            .background(RoundedRectangle(cornerRadius: 10).fill(Color(.tertiarySystemBackground)))
            Text("支持：SELECT 列 / * / count(*) FROM 表 [WHERE 列 运算符 值 AND ...] [ORDER BY 列 ASC|DESC] [LIMIT n]")
                .font(.caption2)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding()
        .background(RoundedRectangle(cornerRadius: 14).fill(Color(.secondarySystemBackground)))
    }

    private var actionRow: some View {
        HStack(spacing: 12) {
            Button { core.runQuery() } label: {
                Label("运行", systemImage: "play.fill")
            }
            .buttonStyle(.borderedProminent)

            Button { core.saveCurrentQuery() } label: {
                Label("保存", systemImage: "square.and.arrow.down")
            }
            .buttonStyle(.bordered)

            Button { Task { await core.requestAIExplanation() } } label: {
                Label("AI 讲解", systemImage: "sparkles")
            }
            .buttonStyle(.bordered)
        }
    }

    private var resultCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            Label("执行结果", systemImage: "tablecells")
                .font(.subheadline.bold())
            if let r = core.result {
                HStack {
                    Image(systemName: r.isSuccess ? "checkmark.circle.fill" : "xmark.circle.fill")
                        .foregroundStyle(r.isSuccess ? .green : .red)
                    Text(r.message)
                        .font(.caption)
                    Spacer()
                    Text("\(r.elapsedMs) ms")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
                if r.isSuccess {
                    SQLDojoResultTable(columns: r.columns, rows: r.rows)
                }
            } else {
                Text("点击「运行」执行 SQL，结果会显示在这里。")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding()
        .background(RoundedRectangle(cornerRadius: 14).fill(Color(.secondarySystemBackground)))
    }

    private var aiCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            Label("AI 讲解", systemImage: "sparkles")
                .font(.subheadline.bold())
                .foregroundStyle(.purple)
            if core.isLoadingAI {
                HStack {
                    ProgressView()
                    Text("正在生成讲解…")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            } else {
                Text(core.aiExplanation)
                    .font(.caption)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding()
        .background(RoundedRectangle(cornerRadius: 14).fill(Color.purple.opacity(0.10)))
    }

    private var savedCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            Label("我的 SQL（本地保存）", systemImage: "bookmark")
                .font(.subheadline.bold())
            if core.savedQueries.isEmpty {
                Text("还没有保存的查询。")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            } else {
                ForEach(core.savedQueries) { item in
                    HStack(alignment: .top) {
                        Button { core.loadSavedQuery(item) } label: {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(item.sql)
                                    .font(.system(.caption, design: .monospaced))
                                    .lineLimit(2)
                                Text("题号：\(item.challengeID)")
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                            }
                        }
                        Spacer()
                        Button { core.deleteSavedQuery(item.id) } label: {
                            Image(systemName: "trash").foregroundStyle(.red)
                        }
                        .buttonStyle(.borderless)
                    }
                    .padding(8)
                    .background(RoundedRectangle(cornerRadius: 10).fill(Color(.tertiarySystemBackground)))
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding()
        .background(RoundedRectangle(cornerRadius: 14).fill(Color(.secondarySystemBackground)))
    }
}

// MARK: - 表格渲染（文字使用 SwiftUI Text，不在 Canvas 中绘制）

private struct SQLDojoResultTable: View {
    let columns: [String]
    let rows: [[String]]

    var body: some View {
        ScrollView(.horizontal) {
            VStack(alignment: .leading, spacing: 0) {
                HStack(spacing: 0) {
                    ForEach(columns, id: \.self) { c in
                        Text(c)
                            .font(.caption.bold())
                            .frame(width: 110, alignment: .leading)
                            .padding(8)
                            .background(Color.blue.opacity(0.18))
                    }
                }
                ForEach(rows.indices, id: \.self) { ri in
                    HStack(spacing: 0) {
                        ForEach(rows[ri].indices, id: \.self) { ci in
                            Text(rows[ri][ci])
                                .font(.system(.caption, design: .monospaced))
                                .frame(width: 110, alignment: .leading)
                                .padding(8)
                                .background(ri % 2 == 0 ? Color.gray.opacity(0.10) : Color.clear)
                        }
                    }
                }
            }
        }
        .frame(height: min(260, CGFloat(38 * (1 + rows.count))))
        .background(RoundedRectangle(cornerRadius: 8).stroke(Color.gray.opacity(0.3)))
    }
}

private struct SQLDojoTableBrowser: View {
    let tables: [SQLDojoTable]
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    ForEach(tables) { t in
                        VStack(alignment: .leading, spacing: 6) {
                            Text(t.name).font(.headline)
                            SQLDojoResultTable(
                                columns: t.columns.map { $0.name },
                                rows: t.rows.map { $0.map { $0.display } }
                            )
                        }
                    }
                }
                .padding()
            }
            .navigationTitle("内置数据表")
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("完成") { dismiss() }
                }
            }
        }
    }
}
