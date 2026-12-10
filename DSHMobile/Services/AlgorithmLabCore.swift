import Foundation

// MARK: - 算法枚举

/// 支持的四种基础排序算法
enum SortAlgorithm: String, Codable, CaseIterable, Identifiable, Hashable {
    case bubble
    case selection
    case insertion
    case quick

    var id: String { rawValue }

    var name: String {
        switch self {
        case .bubble: return "冒泡排序"
        case .selection: return "选择排序"
        case .insertion: return "插入排序"
        case .quick: return "快速排序"
        }
    }

    var icon: String {
        switch self {
        case .bubble: return "waveform.path"
        case .selection: return "checkmark.circle"
        case .insertion: return "arrow.right"
        case .quick: return "bolt.fill"
        }
    }

    var timeComplexity: String {
        switch self {
        case .quick: return "O(n log n) 平均"
        default: return "O(n²)"
        }
    }

    var spaceComplexity: String {
        switch self {
        case .quick: return "O(log n) 递归"
        default: return "O(1)"
        }
    }

    var isStable: Bool {
        switch self {
        case .bubble, .insertion: return true
        case .selection, .quick: return false
        }
    }

    /// 中文原理说明
    var summary: String {
        switch self {
        case .bubble:
            return "相邻两元素两两比较，逆序就交换，每一轮把最大的元素「浮」到末尾。实现最简单，但比较与交换次数较多。"
        case .selection:
            return "每轮在未排序区间找出最小值，与区间首位交换。交换次数少，但比较次数固定，属于不稳定排序。"
        case .insertion:
            return "像整理扑克牌，把每个新元素插入到前面已排好序的合适位置。对近乎有序的数据效率很高，且稳定。"
        case .quick:
            return "选取基准值，把小于基准的元素放左边、大于的放右边，再递归处理两侧。平均性能最好，最坏情况下退化。"
        }
    }
}

// MARK: - 数据模型

/// 一步可视化快照：记录数组状态 + 高亮下标
struct SortStep: Identifiable, Codable, Hashable {
    var id: Int
    var array: [Int]
    var comparing: [Int]
    var swapping: [Int]
    var sorted: [Int]
    var pivot: Int?
    var note: String
}

/// 运行统计
struct SortStats: Codable, Hashable {
    var comparisons: Int = 0
    var swaps: Int = 0
    var steps: Int = 0
    var elementCount: Int = 0
}

/// 一次生成的完整结果
struct SortResult {
    var steps: [SortStep]
    var stats: SortStats
}

/// 最近一次使用记录（持久化到 UserDefaults）
struct RecentRun: Codable, Identifiable, Hashable {
    var id: UUID = UUID()
    var algorithm: SortAlgorithm
    var numbers: [Int]
    var timestamp: Double
}

// MARK: - 核心逻辑

final class AlgorithmLabCore: ObservableObject {
    @Published var selectedAlgorithm: SortAlgorithm = .bubble
    @Published var recents: [RecentRun] = []

    private static let recentsKey = "algorithm_lab_recents_v1"
    private static let lastAlgoKey = "algorithm_lab_last_algorithm_v1"
    private static let maxElements = 24
    private static let maxRecents = 8
    private let defaults = UserDefaults.standard

    init() {
        if let raw = defaults.string(forKey: Self.lastAlgoKey),
           let algorithm = SortAlgorithm(rawValue: raw) {
            selectedAlgorithm = algorithm
        }
        recents = Self.loadRecents()
    }

    // MARK: 输入处理

    /// 解析用户输入，兼容中英文逗号、空格、换行，最多取 24 个整数
    func parseInput(_ text: String) -> [Int] {
        let normalized = text.replacingOccurrences(of: "，", with: " ")
            .replacingOccurrences(of: ",", with: " ")
            .replacingOccurrences(of: "、", with: " ")
        let parts = normalized.split(whereSeparator: { $0 == " " || $0 == "\n" || $0 == "\t" })
        var result: [Int] = []
        for part in parts.prefix(Self.maxElements) {
            if let value = Int(part) { result.append(value) }
        }
        return result
    }

    /// 随机生成 5~24 个介于 5...99 的整数
    func randomNumbers(count: Int) -> [Int] {
        let clamped = max(5, min(Self.maxElements, count))
        return (0..<clamped).map { _ in Int.random(in: 5...99) }
    }

    func format(_ numbers: [Int]) -> String {
        numbers.map { String($0) }.joined(separator: " ")
    }

    // MARK: 步骤生成

    func generateSteps(algorithm: SortAlgorithm? = nil, input: [Int]) -> SortResult {
        let algo = algorithm ?? selectedAlgorithm
        switch algo {
        case .bubble: return Self.bubbleSortSteps(input: input)
        case .selection: return Self.selectionSortSteps(input: input)
        case .insertion: return Self.insertionSortSteps(input: input)
        case .quick: return Self.quickSortSteps(input: input)
        }
    }

    // MARK: 冒泡排序

    private static func bubbleSortSteps(input: [Int]) -> SortResult {
        var arr = input
        var steps: [SortStep] = []
        var comparisons = 0
        var swaps = 0
        var sorted: [Int] = []
        var id = 0

        func emit(comparing: [Int] = [], swapping: [Int] = [], note: String) {
            steps.append(SortStep(id: id, array: arr, comparing: comparing,
                                  swapping: swapping, sorted: sorted, pivot: nil, note: note))
            id += 1
        }

        emit(note: "初始数组：\(input.map { String($0) }.joined(separator: " "))")
        let n = arr.count
        if n >= 2 {
            for i in 0..<(n - 1) {
                var swappedThisRound = false
                for j in 0..<(n - 1 - i) {
                    comparisons += 1
                    emit(comparing: [j, j + 1], note: "比较第 \(j + 1) 与第 \(j + 2) 个元素")
                    if arr[j] > arr[j + 1] {
                        arr.swapAt(j, j + 1)
                        swaps += 1
                        swappedThisRound = true
                        emit(swapping: [j, j + 1], note: "顺序颠倒，交换两元素")
                    }
                }
                sorted.insert(n - 1 - i, at: 0)
                if !swappedThisRound { break }
            }
        }
        sorted = Array(arr.indices)
        emit(note: "排序完成")
        return SortResult(steps: steps,
                          stats: SortStats(comparisons: comparisons, swaps: swaps,
                                           steps: steps.count, elementCount: n))
    }

    // MARK: 选择排序

    private static func selectionSortSteps(input: [Int]) -> SortResult {
        var arr = input
        var steps: [SortStep] = []
        var comparisons = 0
        var swaps = 0
        var sorted: [Int] = []
        var id = 0

        func emit(comparing: [Int] = [], swapping: [Int] = [], note: String) {
            steps.append(SortStep(id: id, array: arr, comparing: comparing,
                                  swapping: swapping, sorted: sorted, pivot: nil, note: note))
            id += 1
        }

        emit(note: "初始数组：\(input.map { String($0) }.joined(separator: " "))")
        let n = arr.count
        if n >= 2 {
            for i in 0..<(n - 1) {
                var minIndex = i
                emit(comparing: [i], note: "从第 \(i + 1) 位开始寻找最小值")
                for j in (i + 1)..<n {
                    comparisons += 1
                    emit(comparing: [j, minIndex], note: "比较 \(arr[j]) 与当前最小值 \(arr[minIndex])")
                    if arr[j] < arr[minIndex] { minIndex = j }
                }
                if minIndex != i {
                    arr.swapAt(i, minIndex)
                    swaps += 1
                    emit(swapping: [i, minIndex], note: "将最小值交换到第 \(i + 1) 位")
                }
                sorted.append(i)
            }
        }
        sorted = Array(arr.indices)
        emit(note: "排序完成")
        return SortResult(steps: steps,
                          stats: SortStats(comparisons: comparisons, swaps: swaps,
                                           steps: steps.count, elementCount: n))
    }

    // MARK: 插入排序

    private static func insertionSortSteps(input: [Int]) -> SortResult {
        var arr = input
        var steps: [SortStep] = []
        var comparisons = 0
        var swaps = 0
        var sorted: [Int] = []
        var id = 0

        func emit(comparing: [Int] = [], swapping: [Int] = [], note: String) {
            steps.append(SortStep(id: id, array: arr, comparing: comparing,
                                  swapping: swapping, sorted: sorted, pivot: nil, note: note))
            id += 1
        }

        emit(note: "初始数组：\(input.map { String($0) }.joined(separator: " "))")
        let n = arr.count
        if n >= 2 {
            for i in 1..<n {
                let key = arr[i]
                emit(comparing: [i], note: "取出第 \(i + 1) 个元素 \(key) 准备插入")
                var j = i
                while j > 0 && arr[j - 1] > key {
                    comparisons += 1
                    emit(comparing: [j - 1, j], note: "\(arr[j - 1]) 大于 \(key)，继续向前")
                    arr[j] = arr[j - 1]
                    swaps += 1
                    j -= 1
                    emit(swapping: [j, j + 1], note: "元素后移一位")
                }
                arr[j] = key
                emit(swapping: [j], note: "将 \(key) 插入第 \(j + 1) 位")
            }
        }
        sorted = Array(arr.indices)
        emit(note: "排序完成")
        return SortResult(steps: steps,
                          stats: SortStats(comparisons: comparisons, swaps: swaps,
                                           steps: steps.count, elementCount: n))
    }

    // MARK: 快速排序

    private static func quickSortSteps(input: [Int]) -> SortResult {
        var arr = input
        var steps: [SortStep] = []
        var comparisons = 0
        var swaps = 0
        var sorted: [Int] = []
        var id = 0

        func emit(comparing: [Int] = [], swapping: [Int] = [], pivot: Int? = nil, note: String) {
            steps.append(SortStep(id: id, array: arr, comparing: comparing,
                                  swapping: swapping, sorted: sorted, pivot: pivot, note: note))
            id += 1
        }

        func markSorted(_ index: Int) {
            if !sorted.contains(index) { sorted.append(index) }
        }

        func quick(_ low: Int, _ high: Int) {
            if low > high { return }
            if low == high {
                markSorted(low)
                return
            }
            let pivotValue = arr[high]
            emit(comparing: [high], pivot: high, note: "选取基准值 \(pivotValue)")
            var i = low
            for j in low..<high {
                comparisons += 1
                emit(comparing: [j, high], pivot: high, note: "比较 \(arr[j]) 与基准 \(pivotValue)")
                if arr[j] < pivotValue {
                    if i != j {
                        arr.swapAt(i, j)
                        swaps += 1
                        emit(swapping: [i, j], pivot: high, note: "交换到基准左侧")
                    }
                    i += 1
                }
            }
            if i != high {
                arr.swapAt(i, high)
                swaps += 1
                emit(swapping: [i, high], note: "基准归位到第 \(i + 1) 位")
            }
            markSorted(i)
            quick(low, i - 1)
            quick(i + 1, high)
        }

        emit(note: "初始数组：\(input.map { String($0) }.joined(separator: " "))")
        if !arr.isEmpty { quick(0, arr.count - 1) }
        sorted = Array(arr.indices)
        emit(note: "排序完成")
        return SortResult(steps: steps,
                          stats: SortStats(comparisons: comparisons, swaps: swaps,
                                           steps: steps.count, elementCount: arr.count))
    }

    // MARK: 持久化

    func setAlgorithm(_ algorithm: SortAlgorithm) {
        selectedAlgorithm = algorithm
        defaults.set(algorithm.rawValue, forKey: Self.lastAlgoKey)
    }

    func saveRecent(numbers: [Int]) {
        guard !numbers.isEmpty else { return }
        let run = RecentRun(algorithm: selectedAlgorithm,
                            numbers: numbers,
                            timestamp: Date().timeIntervalSince1970)
        var list = recents
        list.removeAll { $0.numbers == numbers && $0.algorithm == selectedAlgorithm }
        list.insert(run, at: 0)
        if list.count > Self.maxRecents { list = Array(list.prefix(Self.maxRecents)) }
        recents = list
        persistRecents()
    }

    func clearRecents() {
        recents = []
        persistRecents()
    }

    private func persistRecents() {
        guard let data = try? JSONEncoder().encode(recents) else { return }
        defaults.set(data, forKey: Self.recentsKey)
    }

    private static func loadRecents() -> [RecentRun] {
        guard let data = UserDefaults.standard.data(forKey: recentsKey),
              let list = try? JSONDecoder().decode([RecentRun].self, from: data) else {
            return []
        }
        return Array(list.prefix(maxRecents))
    }

    func timeLabel(_ run: RecentRun) -> String {
        let formatter = DateFormatter()
        formatter.dateFormat = "MM/dd HH:mm"
        return formatter.string(from: Date(timeIntervalSince1970: run.timestamp))
    }
}
