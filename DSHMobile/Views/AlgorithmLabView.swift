import SwiftUI
import Foundation

// 主视图：无参构造，可直接 .sheet { AlgorithmLabView() }
struct AlgorithmLabView: View {
    @StateObject private var core = AlgorithmLabCore()
    @State private var inputText = "5 3 8 1 9 2 7"
    @State private var steps: [SortStep] = []
    @State private var lastResult: SortResult?
    @State private var currentNumbers: [Int] = []
    @State private var currentStep = 0
    @State private var isPlaying = false
    @State private var speed: Double = 0.6
    @State private var hintText = "输入数字后点击「生成步骤」开始可视化"

    private let barMaxWidth: CGFloat = 210

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 18) {
                    headerCard
                    inputSection
                    algorithmSection
                    if !steps.isEmpty {
                        controlSection
                        visualizationSection
                        statsSection
                    }
                    infoSection
                    recentsSection
                }
                .padding()
            }
            .background(Color(.systemGroupedBackground))
            .navigationTitle("算法可视化实验室")
            .navigationBarTitleDisplayMode(.inline)
            .onReceive(Timer.publish(every: speed, on: .main, in: .common).autoconnect()) { _ in
                advanceIfPlaying()
            }
        }
    }

    // MARK: - 顶部卡片

    private var headerCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                Image(systemName: "arrow.up.arrow.down.circle").font(.title2.weight(.semibold))
                Text("一步一步，看见排序如何发生").font(.subheadline.weight(.medium))
            }
            Text(hintText).font(.caption).foregroundStyle(.white.opacity(0.9))
                .fixedSize(horizontal: false, vertical: true)
        }
        .foregroundStyle(.white)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(16)
        .background(LinearGradient(colors: [.indigo, .blue, .cyan.opacity(0.85)],
                                   startPoint: .topLeading, endPoint: .bottomTrailing))
        .clipShape(RoundedRectangle(cornerRadius: 18))
        .shadow(color: .blue.opacity(0.2), radius: 10, y: 4)
    }

    // MARK: - 输入区

    private var inputSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            sectionTitle("输入数组", icon: "number")
            HStack(spacing: 8) {
                TextField("输入数字，用空格分隔", text: $inputText)
                    .textFieldStyle(.roundedBorder)
                    .keyboardType(.numbersAndPunctuation)
                Button("随机") { generateRandom() }
                    .buttonStyle(.bordered)
            }
            HStack(spacing: 10) {
                Button {
                    applyInput()
                } label: {
                    Label("生成步骤", systemImage: "wand.and.stars")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                Button {
                    clearAll()
                } label: {
                    Label("清空", systemImage: "trash")
                }
                .buttonStyle(.bordered)
            }
            Text("最多 24 个整数，支持空格、逗号分隔；负数也可参与排序")
                .font(.caption).foregroundStyle(.secondary)
        }
        .cardStyle()
    }

    // MARK: - 算法选择

    private var algorithmSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            sectionTitle("选择算法", icon: "cpu")
            Picker("算法", selection: Binding(
                get: { core.selectedAlgorithm },
                set: { newAlgorithm in
                    core.setAlgorithm(newAlgorithm)
                    if !currentNumbers.isEmpty { start(with: currentNumbers) }
                }
            )) {
                ForEach(SortAlgorithm.allCases, id: \.self) { algo in
                    Text(algo.name).tag(algo)
                }
            }
            .pickerStyle(.segmented)
        }
        .cardStyle()
    }

    // MARK: - 播放控制

    private var controlSection: some View {
        VStack(spacing: 12) {
            HStack(spacing: 10) {
                Button {
                    isPlaying.toggle()
                } label: {
                    Label(isPlaying ? "暂停" : "播放",
                          systemImage: isPlaying ? "pause.fill" : "play.fill")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                Button { stepForward() } label: {
                    Label("单步", systemImage: "forward.frame")
                }
                .buttonStyle(.bordered)
                Button {
                    currentStep = 0
                    isPlaying = false
                } label: {
                    Label("重置", systemImage: "backward.end.fill")
                }
                .buttonStyle(.bordered)
            }
            HStack(spacing: 10) {
                Text("速度").font(.caption).foregroundStyle(.secondary)
                Slider(value: $speed, in: 0.15...1.2, step: 0.05)
                Text(String(format: "%.2f 秒/步", speed))
                    .font(.caption).monospacedDigit().foregroundStyle(.secondary)
            }
            ProgressView(value: Double(currentStep),
                         total: Double(max(steps.count - 1, 1)))
            Text("第 \(currentStep + 1) / \(steps.count) 步")
                .font(.caption).foregroundStyle(.secondary)
        }
        .cardStyle()
    }

    // MARK: - 可视化区

    private var visualizationSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            sectionTitle("排序过程", icon: "chart.bar.fill")
            if currentStep < steps.count {
                stepContent(steps[currentStep])
            }
        }
        .cardStyle()
    }

    private func stepContent(_ step: SortStep) -> some View {
        let maxValue = max(1, step.array.map { abs($0) }.max() ?? 1)
        return VStack(alignment: .leading, spacing: 10) {
            Text(step.note)
                .font(.subheadline).foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            LazyVStack(spacing: 6) {
                ForEach(step.array.indices, id: \.self) { index in
                    barRow(index: index, value: step.array[index],
                           step: step, maxValue: maxValue)
                }
            }
            legendRow
        }
    }

    private func barRow(index: Int, value: Int, step: SortStep, maxValue: Int) -> some View {
        let isComparing = step.comparing.contains(index)
        let isSwapping = step.swapping.contains(index)
        let isPivot = step.pivot == index
        let isSorted = step.sorted.contains(index)
        let color: Color = isSwapping ? .pink
            : (isComparing ? .orange : (isPivot ? .purple : (isSorted ? .green : .blue)))
        let width = max(10, CGFloat(abs(value)) / CGFloat(maxValue) * barMaxWidth)

        return HStack(spacing: 8) {
            Text("\(index + 1)")
                .font(.caption2).foregroundStyle(.secondary)
                .frame(width: 18, alignment: .trailing)
            ZStack(alignment: .leading) {
                Rectangle().fill(Color.gray.opacity(0.12))
                    .frame(width: barMaxWidth, height: 20)
                    .cornerRadius(6)
                Rectangle()
                    .fill(LinearGradient(colors: [color.opacity(0.7), color],
                                         startPoint: .leading, endPoint: .trailing))
                    .frame(width: width, height: 20)
                    .cornerRadius(6)
                Text("\(value)")
                    .font(.caption2.weight(.bold)).foregroundStyle(.white)
                    .padding(.leading, 6)
            }
            Spacer(minLength: 0)
        }
        .animation(.spring(response: 0.3), value: value)
    }

    private var legendRow: some View {
        HStack(spacing: 12) {
            legendDot("比较", .orange)
            legendDot("交换", .pink)
            legendDot("基准", .purple)
            legendDot("已就位", .green)
        }
        .font(.caption2).foregroundStyle(.secondary)
        .padding(.top, 4)
    }

    private func legendDot(_ title: String, _ color: Color) -> some View {
        HStack(spacing: 4) {
            Circle().fill(color).frame(width: 7, height: 7)
            Text(title)
        }
    }

    // MARK: - 统计区

    private var statsSection: some View {
        let stats = lastResult?.stats ?? SortStats()
        return VStack(alignment: .leading, spacing: 10) {
            sectionTitle("运行统计", icon: "number")
            HStack(spacing: 10) {
                statCell("比较次数", value: "\(stats.comparisons)", color: .orange)
                statCell("交换次数", value: "\(stats.swaps)", color: .pink)
                statCell("播放步数", value: "\(stats.steps)", color: .blue)
            }
        }
        .cardStyle()
    }

    private func statCell(_ title: String, value: String, color: Color) -> some View {
        VStack(spacing: 4) {
            Text(value).font(.title3.weight(.bold)).monospacedDigit().foregroundStyle(color)
            Text(title).font(.caption).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 10)
        .background(color.opacity(0.1), in: RoundedRectangle(cornerRadius: 12))
    }

    // MARK: - 算法说明卡片

    private var infoSection: some View {
        let algo = core.selectedAlgorithm
        return VStack(alignment: .leading, spacing: 10) {
            sectionTitle("算法说明", icon: "book.fill")
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Image(systemName: algo.icon).foregroundStyle(.indigo)
                    Text(algo.name).font(.headline)
                    Spacer()
                    Text(algo.isStable ? "稳定排序" : "不稳定排序")
                        .font(.caption.weight(.semibold))
                        .padding(.horizontal, 10).padding(.vertical, 4)
                        .background((algo.isStable ? Color.green : Color.orange).opacity(0.15),
                                    in: Capsule())
                        .foregroundStyle(algo.isStable ? .green : .orange)
                }
                infoRow("时间复杂度", algo.timeComplexity)
                infoRow("空间复杂度", algo.spaceComplexity)
                Text(algo.summary)
                    .font(.subheadline).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(14)
            .background(Color(.secondarySystemGroupedBackground),
                        in: RoundedRectangle(cornerRadius: 14))
        }
    }

    private func infoRow(_ title: String, _ value: String) -> some View {
        HStack {
            Text(title).font(.subheadline).foregroundStyle(.secondary)
            Spacer()
            Text(value).font(.subheadline.weight(.semibold)).monospacedDigit()
        }
    }

    // MARK: - 最近使用

    private var recentsSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                sectionTitle("最近使用", icon: "clock.arrow.circlepath")
                Spacer()
                if !core.recents.isEmpty {
                    Button("清空") { core.clearRecents() }
                        .font(.caption).buttonStyle(.plain).foregroundStyle(.red)
                }
            }
            if core.recents.isEmpty {
                Text("还没有记录，生成一次步骤后会自动保存")
                    .font(.caption).foregroundStyle(.secondary)
            } else {
                LazyVStack(spacing: 8) {
                    ForEach(core.recents) { run in
                        Button {
                            core.setAlgorithm(run.algorithm)
                            inputText = core.format(run.numbers)
                            start(with: run.numbers)
                        } label: {
                            HStack {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(run.algorithm.name)
                                        .font(.subheadline.weight(.semibold))
                                    Text(core.format(run.numbers))
                                        .font(.caption).foregroundStyle(.secondary).lineLimit(1)
                                }
                                Spacer()
                                Text(core.timeLabel(run))
                                    .font(.caption2).foregroundStyle(.tertiary)
                            }
                            .padding(10)
                            .background(Color(.secondarySystemGroupedBackground),
                                        in: RoundedRectangle(cornerRadius: 12))
                        }
                        .buttonStyle(.plain)
                        .foregroundStyle(.primary)
                    }
                }
            }
        }
    }

    // MARK: - 通用组件

    private func sectionTitle(_ title: String, icon: String) -> some View {
        HStack(spacing: 6) {
            Image(systemName: icon).foregroundStyle(.indigo)
            Text(title).font(.headline)
            Spacer()
        }
    }

    // MARK: - 行为

    private func generateRandom() {
        let numbers = core.randomNumbers(count: Int.random(in: 8...14))
        inputText = core.format(numbers)
        start(with: numbers)
    }

    private func applyInput() {
        let numbers = core.parseInput(inputText)
        guard numbers.count >= 2 else {
            hintText = "请至少输入 2 个数字"
            return
        }
        start(with: numbers)
    }

    private func start(with numbers: [Int]) {
        let result = core.generateSteps(algorithm: core.selectedAlgorithm, input: numbers)
        steps = result.steps
        lastResult = result
        currentNumbers = numbers
        currentStep = 0
        isPlaying = false
        core.saveRecent(numbers: numbers)
        hintText = "已生成 \(result.steps.count) 个步骤 · \(core.selectedAlgorithm.name)"
    }

    private func clearAll() {
        steps = []
        lastResult = nil
        currentNumbers = []
        currentStep = 0
        isPlaying = false
        inputText = ""
        hintText = "输入数字后点击「生成步骤」开始可视化"
    }

    private func stepForward() {
        isPlaying = false
        if currentStep < steps.count - 1 { currentStep += 1 }
    }

    private func advanceIfPlaying() {
        guard isPlaying, !steps.isEmpty else { return }
        if currentStep < steps.count - 1 {
            currentStep += 1
        } else {
            isPlaying = false
        }
    }
}

// MARK: - 卡片样式

private struct CardBackground: ViewModifier {
    func body(content: Content) -> some View {
        content
            .padding(14)
            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 16))
    }
}

private extension View {
    func cardStyle() -> some View {
        modifier(CardBackground())
    }
}
