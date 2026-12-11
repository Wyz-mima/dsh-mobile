import SwiftUI

// AI Token 成本估算器：本地粗估 token + 多模型单价对比 + 本地历史 + 匿名 AI 降级建议
struct TokenCostLabView: View {
    @StateObject private var core = TokenCostLabCore()

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 18) {
                    headerCard
                    inputCard
                    presetCard
                    comparisonCard
                    aiCard
                    historyCard
                }
                .padding(16)
            }
            .background(Color.gray.opacity(0.06))
            .navigationTitle("Token 成本实验室")
            .navigationBarTitleDisplayMode(.inline)
        }
    }

    // MARK: 顶部说明卡
    private var headerCard: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("AI Token 成本估算器")
                .font(.title2.bold())
            Text("本地粗估 token，按多家模型单价对比单次 / 批量 / 月度成本。估算结果存本地，AI 建议失败自动降级。")
                .font(.subheadline)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding()
        .background(
            LinearGradient(colors: [.blue, .purple], startPoint: .topLeading, endPoint: .bottomTrailing)
                .opacity(0.16),
            in: RoundedRectangle(cornerRadius: 16)
        )
        .overlay {
            RoundedRectangle(cornerRadius: 16).strokeBorder(.purple.opacity(0.25))
        }
    }

    // MARK: 输入与参数卡
    private var inputCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            Label("输入文本与调用参数", systemImage: "text.bubble")
                .font(.headline)

            TextEditor(text: $core.inputText)
                .frame(minHeight: 90)
                .padding(6)
                .background(Color.gray.opacity(0.08), in: RoundedRectangle(cornerRadius: 12))
                .overlay {
                    RoundedRectangle(cornerRadius: 12).strokeBorder(.gray.opacity(0.25))
                }

            HStack {
                Text("估算输入 Token").font(.subheadline)
                Spacer()
                Text("\(core.inputTokens)")
                    .fontWeight(.semibold)
                    .foregroundStyle(.blue)
                    .monospacedDigit()
            }

            stepperRow(title: "输出 Token", value: $core.estimatedOutputTokens, range: 0...10000, step: 50)
            stepperRow(title: "批量次数", value: $core.batchRuns, range: 1...10000, step: 10)
            stepperRow(title: "每日调用", value: $core.dailyRuns, range: 1...1000, step: 1)
            stepperRow(title: "月度天数", value: $core.monthlyDays, range: 1...31, step: 1)

            Button {
                core.saveCurrentEstimate()
            } label: {
                Label("保存本次估算到历史", systemImage: "square.and.arrow.down")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
        }
        .tokenCostLabCard()
    }

    private func stepperRow(title: String, value: Binding<Int>, range: ClosedRange<Int>, step: Int) -> some View {
        HStack {
            Text(title).font(.subheadline)
            Spacer()
            Stepper(value: value, in: range, step: step) {
                Text("\(value.wrappedValue)")
                    .font(.subheadline)
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
            }
        }
    }

    // MARK: 模型选择卡
    private var presetCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            Label("选择计价模型", systemImage: "cpu")
                .font(.headline)

            Picker("模型", selection: $core.selectedPresetIndex) {
                ForEach(0..<core.presets.count, id: \.self) { index in
                    Text(core.presets[index].name).tag(index)
                }
            }
            .pickerStyle(.menu)

            Text("\(core.selectedPreset.vendor) · 输入 \(core.selectedPreset.inputPrice) 美元/1M · 输出 \(core.selectedPreset.outputPrice) 美元/1M")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .tokenCostLabCard()
    }

    // MARK: 单价对比卡
    private var comparisonCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            Label("多模型单价对比（美元）", systemImage: "chart.bar")
                .font(.headline)

            ForEach(core.buildComparisonRows()) { row in
                comparisonRow(row)
            }
        }
        .tokenCostLabCard()
    }

    private func comparisonRow(_ row: TokenCostLabComparisonRow) -> some View {
        let isSelected = row.preset.name == core.selectedPreset.name
        return VStack(alignment: .leading, spacing: 5) {
            HStack {
                Text(row.preset.name).fontWeight(.semibold)
                if isSelected {
                    Text("当前")
                        .font(.caption2)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(.blue.opacity(0.2), in: Capsule())
                        .foregroundStyle(.blue)
                }
                Spacer()
                Text(String(format: "$%.4f / 次", row.unitCost))
                    .font(.subheadline)
                    .monospacedDigit()
                    .foregroundStyle(.green)
            }
            HStack(spacing: 12) {
                Text("批量 \(core.batchRuns) 次: $\(String(format: "%.2f", row.batchCost))")
                Text("月度: $\(String(format: "%.2f", row.monthlyCost))")
            }
            .font(.caption)
            .foregroundStyle(.secondary)
        }
        .padding(10)
        .background(
            (isSelected ? Color.blue.opacity(0.10) : Color.gray.opacity(0.07)),
            in: RoundedRectangle(cornerRadius: 10)
        )
    }

    // MARK: AI 省钱建议卡
    private var aiCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            Label("AI 省钱建议", systemImage: "sparkles")
                .font(.headline)

            Button {
                Task {
                    await core.requestAISuggestion()
                }
            } label: {
                HStack {
                    if core.isLoadingAI {
                        ProgressView()
                    }
                    Text(core.isLoadingAI ? "生成中…" : "向 AI 要省钱建议")
                }
                .frame(maxWidth: .infinity)
            }
            .buttonStyle(.bordered)
            .disabled(core.isLoadingAI)

            Text(core.aiSuggestion)
                .font(.footnote)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(10)
                .background(.thinMaterial, in: RoundedRectangle(cornerRadius: 10))
        }
        .tokenCostLabCard()
    }

    // MARK: 本地历史卡
    private var historyCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Label("历史记录（本地）", systemImage: "clock.arrow.circlepath")
                    .font(.headline)
                Spacer()
                Button("清空") {
                    core.clearAllRecords()
                }
                .font(.caption)
                .foregroundStyle(.red)
            }

            if core.records.isEmpty {
                Text("暂无记录，先在上方保存一次估算。")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            } else {
                ForEach(core.records) { record in
                    historyRow(record)
                }
            }
        }
        .tokenCostLabCard()
    }

    private func historyRow(_ record: TokenCostLabRecord) -> some View {
        HStack(spacing: 8) {
            VStack(alignment: .leading, spacing: 2) {
                Text(record.modelName)
                    .font(.subheadline.weight(.semibold))
                Text(record.textPreview.isEmpty ? "（空文本）" : record.textPreview)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                Text(tokenCostLabDateString(record.date))
                    .font(.caption2)
                    .foregroundStyle(.tertiary)
            }
            Spacer()
            Text(String(format: "$%.4f", record.unitCost))
                .font(.caption)
                .monospacedDigit()
                .foregroundStyle(.green)
            Button {
                core.deleteRecord(id: record.id)
            } label: {
                Image(systemName: "trash").foregroundStyle(.red)
            }
            .buttonStyle(.plain)
        }
        .padding(8)
        .background(Color.gray.opacity(0.07), in: RoundedRectangle(cornerRadius: 10))
    }

    private func tokenCostLabDateString(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.dateStyle = .short
        formatter.timeStyle = .short
        return formatter.string(from: date)
    }
}

// MARK: - 私有卡片样式（带模块前缀，避免与工程其他模块冲突）
private extension View {
    func tokenCostLabCard() -> some View {
        self
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding()
            .background(Color.gray.opacity(0.08), in: RoundedRectangle(cornerRadius: 16))
            .overlay {
                RoundedRectangle(cornerRadius: 16).strokeBorder(.gray.opacity(0.15))
            }
    }
}

#Preview {
    TokenCostLabView()
}
