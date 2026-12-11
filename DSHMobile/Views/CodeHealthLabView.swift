import SwiftUI
import UniformTypeIdentifiers

struct CodeHealthLabView: View {
    @StateObject private var core = CodeHealthLabCore()

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    languagePicker
                    editorCard
                    actionRow

                    if let report = core.report {
                        reportSection(report)
                    }

                    if !core.aiReview.isEmpty {
                        aiSection
                    }

                    historySection
                }
                .padding()
            }
            .navigationTitle("代码健康体检")
            .navigationBarTitleDisplayMode(.inline)
            .onAppear {
                if core.report == nil { core.recompute() }
            }
            .fileImporter(
                isPresented: $core.showingFileImporter,
                allowedContentTypes: [.plainText, .sourceCode],
                allowsMultipleSelection: false
            ) { result in
                switch result {
                case .success(let urls):
                    if let url = urls.first { core.loadCode(from: url) }
                case .failure(let error):
                    core.errorMessage = error.localizedDescription
                }
            }
            .alert("操作提示", isPresented: Binding(
                get: { !core.errorMessage.isEmpty },
                set: { _ in core.errorMessage = "" }
            )) {
                Button("确定", role: .cancel) {}
            } message: {
                Text(core.errorMessage)
            }
        }
    }

    // MARK: 语言选择
    private var languagePicker: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("分析语言")
                .font(.subheadline)
                .foregroundStyle(.secondary)
            Picker("语言", selection: $core.language) {
                ForEach(CodeHealthLabLanguage.allCases) { lang in
                    Text(lang.rawValue).tag(lang)
                }
            }
            .pickerStyle(.segmented)
            .onChange(of: core.language) { _, _ in
                core.recompute()
            }
        }
    }

    // MARK: 代码输入
    private var editorCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Label("代码输入", systemImage: "chevron.left.forwardslash.chevron.right")
                    .font(.headline)
                Spacer()
                Text("\(core.sourceCode.count) 字符")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            TextEditor(text: $core.sourceCode)
                .frame(minHeight: 180)
                .font(.system(.footnote, design: .monospaced))
                .padding(8)
                .background(.thinMaterial, in: RoundedRectangle(cornerRadius: 12))
                .overlay {
                    RoundedRectangle(cornerRadius: 12)
                        .stroke(.quaternary, lineWidth: 1)
                }
        }
        .padding()
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 16))
    }

    // MARK: 操作区
    private var actionRow: some View {
        HStack(spacing: 10) {
            Button {
                core.analyze()
            } label: {
                Label("开始体检", systemImage: "stethoscope")
                    .font(.caption.bold())
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)

            Button {
                core.showingFileImporter = true
            } label: {
                Label("导入文件", systemImage: "folder")
                    .font(.caption.bold())
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.bordered)

            Button {
                Task { await core.requestAIReview() }
            } label: {
                Label("AI 点评", systemImage: "sparkles")
                    .font(.caption.bold())
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.bordered)
            .disabled(core.report == nil || core.aiStatus == .loading)
        }
    }

    // MARK: 体检报告
    private func reportSection(_ report: CodeHealthLabReport) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 16) {
                scoreRing(report.healthScore)
                VStack(alignment: .leading, spacing: 6) {
                    Text("健康评分")
                        .font(.headline)
                    Text(scoreMessage(report.healthScore))
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                    Text("代码 \(report.codeLines) 行 · 注释 \(report.commentLines) 行 · 空白 \(report.blankLines) 行")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            Divider()
            metricGrid(report)
            Divider()
            improvementList(report)
        }
        .padding()
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 16))
    }

    // 环形评分：仅用路径描边，文字用 Text 叠加（不在 Canvas 内绘制文字）
    private func scoreRing(_ score: Int) -> some View {
        ZStack {
            Circle()
                .stroke(Color.secondary.opacity(0.18), lineWidth: 10)
            Circle()
                .trim(from: 0, to: CGFloat(score) / 100)
                .stroke(scoreColor(score), style: StrokeStyle(lineWidth: 10, lineCap: .round))
                .rotationEffect(.degrees(-90))
            Text("\(score)")
                .font(.title2.bold())
        }
        .frame(width: 84, height: 84)
    }

    private func metricGrid(_ report: CodeHealthLabReport) -> some View {
        let items: [(String, String)] = [
            ("注释率", String(format: "%.0f%%", report.commentRatio * 100)),
            ("圈复杂度", "\(report.cyclomaticComplexity)"),
            ("最长函数", "\(report.longestFunctionLines) 行"),
            ("命名问题", "\(report.namingIssues.count)"),
            ("重复代码", "\(report.duplicateLines.count) 组"),
            ("总行数", "\(report.totalLines)")
        ]
        return LazyVGrid(
            columns: [GridItem(.flexible()), GridItem(.flexible())],
            spacing: 10
        ) {
            ForEach(Array(items.enumerated()), id: \.offset) { _, item in
                VStack(alignment: .leading, spacing: 2) {
                    Text(item.0)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Text(item.1)
                        .font(.headline)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(10)
                .background(.thinMaterial, in: RoundedRectangle(cornerRadius: 10))
            }
        }
    }

    private func improvementList(_ report: CodeHealthLabReport) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Label("改进清单", systemImage: "checklist")
                .font(.headline)
            ForEach(Array(report.improvements.enumerated()), id: \.offset) { _, text in
                HStack(alignment: .top, spacing: 8) {
                    Circle()
                        .fill(Color.blue)
                        .frame(width: 6, height: 6)
                        .padding(.top, 6)
                    Text(text)
                        .font(.subheadline)
                }
            }
        }
    }

    // MARK: AI 点评
    private var aiSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Label("AI 深度点评", systemImage: "sparkles")
                    .font(.headline)
                Spacer()
                if core.aiStatus == .degraded {
                    Label("本地降级", systemImage: "wifi.slash")
                        .font(.caption)
                        .foregroundStyle(.orange)
                } else if core.aiStatus == .success {
                    Label("在线", systemImage: "checkmark.circle.fill")
                        .font(.caption)
                        .foregroundStyle(.green)
                }
            }
            if core.aiStatus == .loading {
                HStack(spacing: 8) {
                    ProgressView()
                    Text("生成中…")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            } else {
                Text(core.aiReview)
                    .font(.subheadline)
                    .textSelection(.enabled)
            }
        }
        .padding()
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 16))
    }

    // MARK: 历史记录
    private var historySection: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Label("体检历史", systemImage: "clock.arrow.circlepath")
                    .font(.headline)
                Spacer()
                Button("清空") { core.clearHistory() }
                    .font(.caption)
                    .disabled(core.history.isEmpty)
            }
            if core.history.isEmpty {
                Text("暂无历史，完成一次体检后会自动保存。")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            } else {
                ForEach(core.history) { item in
                    HStack(spacing: 10) {
                        Text("\(item.score)")
                            .font(.headline)
                            .foregroundStyle(scoreColor(item.score))
                            .frame(width: 34)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(item.snippet)
                                .font(.caption)
                                .lineLimit(1)
                            Text(item.language.rawValue + " · " + dateString(item.createdAt))
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                        Button {
                            core.removeHistoryItem(item)
                        } label: {
                            Image(systemName: "trash")
                                .foregroundStyle(.red)
                        }
                        .buttonStyle(.borderless)
                    }
                    .padding(8)
                    .background(.thinMaterial, in: RoundedRectangle(cornerRadius: 10))
                }
            }
        }
        .padding()
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 16))
    }

    private func scoreColor(_ score: Int) -> Color {
        if score >= 80 { return .green }
        if score >= 60 { return .orange }
        return .red
    }

    private func scoreMessage(_ score: Int) -> String {
        if score >= 80 { return "结构良好，继续保持" }
        if score >= 60 { return "基本健康，仍有优化空间" }
        return "需要重点关注与重构"
    }

    private func dateString(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.dateStyle = .short
        formatter.timeStyle = .short
        return formatter.string(from: date)
    }
}
