import SwiftUI

/// AI 声明事实核查台视图：拆解声明、评级、展示历史，全程本地可降级
struct FactCheckLabView: View {
    @StateObject private var core = FactCheckLabCore()
    @State private var draft: String = ""

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    scoreHeader
                    inputSection
                    actionSection
                    resultSection
                    historySection
                }
                .padding(16)
            }
            .background(Color(.systemGroupedBackground))
            .navigationTitle("AI 事实核查台")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("清空") { core.clearHistory() }
                }
            }
        }
    }

    // MARK: 顶部综合可信分

    private var scoreHeader: some View {
        HStack(spacing: 16) {
            scoreRing(value: core.overallScore)
            VStack(alignment: .leading, spacing: 8) {
                Text("综合可信分")
                    .font(.headline)
                Text(core.statusMessage)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                HStack(spacing: 5) {
                    Image(systemName: core.lastSource == .ai ? "sparkles" : "wrench.and.screwdriver")
                    Text(core.lastSource.rawValue)
                }
                .font(.caption.weight(.semibold))
                .foregroundStyle(core.lastSource == .ai ? .blue : .orange)
                .padding(.horizontal, 9)
                .padding(.vertical, 4)
                .background(
                    (core.lastSource == .ai ? Color.blue : Color.orange).opacity(0.14),
                    in: Capsule()
                )
            }
            Spacer(minLength: 0)
        }
        .padding()
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 16))
    }

    /// 纯 SwiftUI 路径绘制圆环，文字用 Text 叠加（不在 Canvas 里画字）
    private func scoreRing(value: Double) -> some View {
        let progress = CGFloat(max(0, min(1, value)))
        return ZStack {
            Circle()
                .stroke(Color.secondary.opacity(0.18), lineWidth: 11)
            Circle()
                .trim(from: 0, to: progress)
                .stroke(
                    LinearGradient(
                        colors: [.blue, .purple],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    ),
                    style: StrokeStyle(lineWidth: 11, lineCap: .round)
                )
                .rotationEffect(.degrees(-90))
                .animation(.easeInOut, value: progress)
            VStack(spacing: 0) {
                Text("\(core.scorePercent)")
                    .font(.system(size: 30, weight: .bold))
                Text("分")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .frame(width: 104, height: 104)
    }

    // MARK: 输入区

    private var inputSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Label("待核查声明", systemImage: "text.quote")
                    .font(.headline)
                Spacer()
                Text("\(draft.count) 字")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            TextEditor(text: $draft)
                .frame(minHeight: 90)
                .padding(6)
                .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 12))
                .overlay(RoundedRectangle(cornerRadius: 12).stroke(Color.blue.opacity(0.25)))
            Button("填入示例声明") { core.applySample(sampleText) }
                .font(.caption)
        }
        .padding()
        .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 16))
    }

    private var sampleText: String {
        "人类已经在火星建立永久城市，且科学家证实水在100摄氏度沸腾；据称该城市人口已超过一百万。"
    }

    // MARK: 操作按钮

    private var actionSection: some View {
        Button {
            Task { await core.analyze(draft) }
        } label: {
            HStack(spacing: 8) {
                if core.isLoading {
                    ProgressView()
                        .tint(.white)
                } else {
                    Image(systemName: "checkmark.shield")
                }
                Text(core.isLoading ? "核查中…" : "开始核查")
            }
            .font(.headline)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 11)
            .background(
                LinearGradient(
                    colors: [.blue, .purple],
                    startPoint: .leading,
                    endPoint: .trailing
                )
            )
            .foregroundStyle(.white)
            .clipShape(RoundedRectangle(cornerRadius: 12))
        }
        .disabled(core.isLoading || draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
    }

    // MARK: 核查明细

    @ViewBuilder
    private var resultSection: some View {
        if core.claims.isEmpty {
            VStack(spacing: 6) {
                Image(systemName: "doc.text.magnifyingglass")
                    .font(.title)
                    .foregroundStyle(.secondary)
                Text("输入声明后点击“开始核查”")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 28)
            .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 16))
        } else {
            VStack(alignment: .leading, spacing: 10) {
                Label("核查明细", systemImage: "list.bullet.rectangle")
                    .font(.headline)
                ForEach(core.claims) { claim in
                    claimCard(claim)
                }
            }
            .padding()
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 16))
        }
    }

    private func claimCard(_ claim: FactCheckLabClaim) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(claim.text)
                .font(.subheadline.weight(.medium))
            HStack(spacing: 8) {
                Text(claim.verdict.displayName)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                    .background(verdictColor(claim.verdict))
                    .clipShape(Capsule())
                Text("置信 \(Int(claim.confidence * 100))%")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            ProgressView(value: claim.confidence)
                .progressViewStyle(.linear)
                .tint(verdictColor(claim.verdict))
            Text(claim.reason)
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .padding(12)
        .background(Color(.tertiarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 12))
    }

    private func verdictColor(_ verdict: FactCheckLabVerdict) -> Color {
        switch verdict {
        case .supported: return .green
        case .mixed: return .orange
        case .uncertain: return .purple
        case .refuted: return .red
        }
    }

    // MARK: 本地历史

    private var historySection: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Label("历史核查", systemImage: "clock.arrow.circlepath")
                    .font(.headline)
                Spacer()
                Text("\(core.records.count) 条")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            if core.records.isEmpty {
                Text("暂无记录，完成一次核查后会自动保存在本机")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .padding(.vertical, 8)
            } else {
                ForEach(core.records) { record in
                    Button { core.display(record: record) } label: {
                        HStack {
                            VStack(alignment: .leading, spacing: 4) {
                                Text(record.input)
                                    .font(.subheadline)
                                    .lineLimit(1)
                                Text(record.createdAt, style: .date)
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                            }
                            Spacer()
                            Text("\(Int(record.overallScore * 100))")
                                .font(.headline)
                                .foregroundStyle(record.fromAI ? .blue : .orange)
                            Image(systemName: "chevron.right")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        .padding(.vertical, 6)
                    }
                    .buttonStyle(.plain)
                    Divider()
                }
            }
        }
        .padding()
        .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 16))
    }
}

#Preview {
    FactCheckLabView()
}
