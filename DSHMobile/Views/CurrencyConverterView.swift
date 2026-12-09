import SwiftUI

/// 汇率换算器界面，可无参初始化：CurrencyConverterView()
struct CurrencyConverterView: View {
    @StateObject private var core = CurrencyConverterCore()

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 18) {
                    statusCard
                    converterCard
                    quickPairsCard
                    historyCard
                }
                .padding()
            }
            .navigationTitle("汇率换算")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button {
                        Task { await core.refreshRates() }
                    } label: {
                        Image(systemName: "arrow.clockwise")
                    }
                    .disabled(core.isLoading)
                }
            }
            .task {
                await core.refreshRates()
            }
        }
    }

    // MARK: - 汇率状态卡片

    private var statusCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Image(systemName: core.isLoading ? "arrow.triangle.2.circlepath" : "checkmark.circle.fill")
                    .foregroundColor(core.isLoading ? .orange : .green)
                Text(core.isLoading ? "正在获取实时汇率…" : "汇率来源：\(core.dataSourceText)")
                    .font(.subheadline)
                Spacer()
            }
            HStack {
                Text("更新时间：\(core.lastUpdateText)")
                    .font(.caption)
                    .foregroundColor(.secondary)
                Spacer()
                Button("刷新汇率") {
                    Task { await core.refreshRates() }
                }
                .font(.caption)
                .disabled(core.isLoading)
            }
            if let message = core.errorMessage {
                Text(message)
                    .font(.caption)
                    .foregroundColor(.orange)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding()
        .background(Color(.secondarySystemBackground))
        .cornerRadius(12)
    }

    // MARK: - 换算卡片

    private var converterCard: some View {
        VStack(spacing: 14) {
            TextField("请输入金额", text: $core.amountText)
                .keyboardType(.decimalPad)
                .textFieldStyle(.roundedBorder)
                .font(.title2)

            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("从")
                        .font(.caption)
                        .foregroundColor(.secondary)
                    Picker("源币种", selection: $core.sourceCode) {
                        ForEach(CurrencyConverterCore.currencyList) { item in
                            Text("\(item.name) \(item.code)").tag(item.code)
                        }
                    }
                    .pickerStyle(.menu)
                }

                Button {
                    core.swapCurrencies()
                } label: {
                    Image(systemName: "arrow.left.arrow.right")
                        .font(.title2)
                        .foregroundColor(.accentColor)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("交换币种")

                VStack(alignment: .leading, spacing: 4) {
                    Text("到")
                        .font(.caption)
                        .foregroundColor(.secondary)
                    Picker("目标币种", selection: $core.targetCode) {
                        ForEach(CurrencyConverterCore.currencyList) { item in
                            Text("\(item.name) \(item.code)").tag(item.code)
                        }
                    }
                    .pickerStyle(.menu)
                }
            }

            VStack(spacing: 6) {
                Text("换算结果")
                    .font(.caption)
                    .foregroundColor(.secondary)
                Text("\(CurrencyConverterCore.symbol(for: core.targetCode))\(CurrencyConverterCore.formatted(core.convertedAmount, code: core.targetCode))")
                    .font(.largeTitle)
                    .bold()
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
                Text("1 \(core.sourceCode) ≈ \(CurrencyConverterCore.formatted(core.convert(amount: 1, from: core.sourceCode, to: core.targetCode), code: core.targetCode)) \(core.targetCode)")
                    .font(.caption)
                    .foregroundColor(.secondary)
            }
            .frame(maxWidth: .infinity)
            .padding()
            .background(Color.accentColor.opacity(0.10))
            .cornerRadius(12)

            Button {
                core.addCurrentToHistory()
            } label: {
                Text("保存到历史")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .disabled(Double(core.amountText) == nil)
        }
        .padding()
        .background(Color(.secondarySystemBackground))
        .cornerRadius(12)
    }

    // MARK: - 常用币种对

    private var quickPairsCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("常用币种对")
                .font(.headline)
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 110))], spacing: 10) {
                ForEach(CurrencyConverterCore.commonPairs) { pair in
                    Button {
                        core.sourceCode = pair.from
                        core.targetCode = pair.to
                    } label: {
                        Text("\(pair.from) → \(pair.to)")
                            .font(.subheadline)
                            .padding(.vertical, 8)
                            .frame(maxWidth: .infinity)
                            .background(
                                RoundedRectangle(cornerRadius: 8)
                                    .fill(core.sourceCode == pair.from && core.targetCode == pair.to
                                          ? Color.accentColor.opacity(0.25)
                                          : Color.accentColor.opacity(0.08))
                            )
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding()
        .background(Color(.secondarySystemBackground))
        .cornerRadius(12)
    }

    // MARK: - 换算历史

    private var historyCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("换算历史")
                    .font(.headline)
                Spacer()
                if !core.history.isEmpty {
                    Button("清空") {
                        core.clearHistory()
                    }
                    .font(.caption)
                    .foregroundColor(.red)
                }
            }
            if core.history.isEmpty {
                Text("暂无换算记录，输入金额后点“保存到历史”")
                    .font(.caption)
                    .foregroundColor(.secondary)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 12)
            } else {
                ForEach(core.history) { record in
                    historyRow(record)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding()
        .background(Color(.secondarySystemBackground))
        .cornerRadius(12)
    }

    private func historyRow(_ record: CurrencyConverterRecord) -> some View {
        HStack {
            VStack(alignment: .leading, spacing: 4) {
                Text("\(CurrencyConverterCore.formatted(record.amount, code: record.fromCode)) \(record.fromCode) → \(CurrencyConverterCore.formatted(record.result, code: record.toCode)) \(record.toCode)")
                    .font(.subheadline)
                Text(formatDate(record.date))
                    .font(.caption)
                    .foregroundColor(.secondary)
            }
            Spacer()
            Button {
                core.sourceCode = record.fromCode
                core.targetCode = record.toCode
                core.amountText = String(record.amount)
            } label: {
                Image(systemName: "arrow.counterclockwise")
                    .foregroundColor(.accentColor)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("恢复该次换算")
        }
        .padding(.vertical, 6)
    }

    private func formatDate(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.dateFormat = "MM-dd HH:mm"
        formatter.locale = Locale(identifier: "zh_CN")
        return formatter.string(from: date)
    }
}
