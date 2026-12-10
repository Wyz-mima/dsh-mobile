import Foundation

// MARK: - 难度
enum SudokuDifficulty: String, Codable, CaseIterable {
    case easy = "简单"
    case medium = "中等"
    case hard = "困难"

    var holeCount: Int {
        switch self {
        case .easy: return 38
        case .medium: return 48
        case .hard: return 56
        }
    }
}

// MARK: - 存档快照
struct SudokuSnapshot: Codable {
    var puzzle: [Int]
    var board: [Int]
    var solution: [Int]
    var difficulty: SudokuDifficulty
    var mistakes: Int
    var elapsed: Int
}

// MARK: - 内置题目
struct SudokuPreset: Identifiable {
    let id = UUID()
    let name: String
    let difficulty: SudokuDifficulty
    let digits: String
}

// MARK: - 数独核心
final class SudokuCore: ObservableObject {
    @Published var puzzle = [Int](repeating: 0, count: 81)
    @Published var board = [Int](repeating: 0, count: 81)
    @Published var solution = [Int](repeating: 0, count: 81)
    @Published var difficulty: SudokuDifficulty = .easy
    @Published var selectedIndex: Int? = nil
    @Published var mistakes = 0
    @Published var elapsedSeconds = 0
    @Published var isComplete = false
    @Published var history: [[Int]] = []

    private var timer: Timer?
    private let saveKey = "dshmobile_sudoku_studio_save_v1"

    static let presets: [SudokuPreset] = [
        SudokuPreset(name: "入门练习", difficulty: .easy,
                     digits: "530070000600195000098000060800060003400803001700020006060000280000419005000080079"),
        SudokuPreset(name: "进阶挑战", difficulty: .medium,
                     digits: "000260701680070090190004500820100040004602900050003028009300074040050036703018000"),
        SudokuPreset(name: "高手对决", difficulty: .hard,
                     digits: "000000907000420180000705026100904000050000040000507009920108000034059000507000000")
    ]

    // MARK: 生成
    static func generateSolution() -> [Int] {
        var grid = [Int](repeating: 0, count: 81)
        _ = fillGrid(&grid)
        return grid
    }

    private static func fillGrid(_ grid: inout [Int]) -> Bool {
        guard let idx = grid.firstIndex(of: 0) else { return true }
        let row = idx / 9
        let col = idx % 9
        var candidates = [Int]()
        for n in 1...9 where isLegal(grid, row: row, col: col, number: n) {
            candidates.append(n)
        }
        candidates.shuffle()
        for n in candidates {
            grid[idx] = n
            if fillGrid(&grid) { return true }
            grid[idx] = 0
        }
        return false
    }

    static func isLegal(_ grid: [Int], row: Int, col: Int, number: Int) -> Bool {
        for c in 0..<9 where grid[row * 9 + c] == number { return false }
        for r in 0..<9 where grid[r * 9 + col] == number { return false }
        let br = (row / 3) * 3
        let bc = (col / 3) * 3
        for r in br..<(br + 3) {
            for c in bc..<(bc + 3) where grid[r * 9 + c] == number { return false }
        }
        return true
    }

    static func makePuzzle(from solution: [Int], difficulty: SudokuDifficulty) -> [Int] {
        var result = solution
        var indices = Array(0..<81)
        indices.shuffle()
        for i in 0..<min(difficulty.holeCount, indices.count) {
            result[indices[i]] = 0
        }
        return result
    }

    // MARK: 求解（校验填数合法性）
    static func solve(_ grid: [Int]) -> [Int]? {
        var g = grid
        return solveInPlace(&g) ? g : nil
    }

    private static func solveInPlace(_ grid: inout [Int]) -> Bool {
        guard let idx = grid.firstIndex(of: 0) else { return true }
        let row = idx / 9
        let col = idx % 9
        for n in 1...9 where isLegal(grid, row: row, col: col, number: n) {
            grid[idx] = n
            if solveInPlace(&grid) { return true }
            grid[idx] = 0
        }
        return false
    }

    // MARK: 对局操作
    func newGame(difficulty d: SudokuDifficulty) {
        let sol = SudokuCore.generateSolution()
        let puz = SudokuCore.makePuzzle(from: sol, difficulty: d)
        apply(puzzle: puz, solution: sol, difficulty: d)
    }

    func loadPreset(_ preset: SudokuPreset) {
        let digits = Array(preset.digits.prefix(81))
        var puz = [Int](repeating: 0, count: 81)
        for i in 0..<digits.count {
            if let n = digits[i].wholeNumberValue, (1...9).contains(n) {
                puz[i] = n
            }
        }
        let sol = SudokuCore.solve(puz) ?? SudokuCore.generateSolution()
        apply(puzzle: puz, solution: sol, difficulty: preset.difficulty)
    }

    private func apply(puzzle p: [Int], solution s: [Int], difficulty d: SudokuDifficulty) {
        puzzle = p
        solution = s
        board = p
        difficulty = d
        selectedIndex = nil
        mistakes = 0
        isComplete = false
        history = []
        elapsedSeconds = 0
        startTimer()
        save()
    }

    func select(index: Int) {
        guard index >= 0, index < 81 else { return }
        selectedIndex = index
    }

    var selectedValue: Int {
        guard let i = selectedIndex else { return 0 }
        return board[i]
    }

    func input(number: Int) {
        guard let idx = selectedIndex, puzzle[idx] == 0, (1...9).contains(number) else { return }
        history.append(board)
        board[idx] = number
        if number != solution[idx] { mistakes += 1 }
        checkCompletion()
        save()
    }

    func erase() {
        guard let idx = selectedIndex, puzzle[idx] == 0, board[idx] != 0 else { return }
        history.append(board)
        board[idx] = 0
        save()
    }

    func undo() {
        guard let last = history.popLast() else { return }
        board = last
        isComplete = false
        save()
    }

    func hint() {
        var candidates = [Int]()
        for i in 0..<81 where puzzle[i] == 0 && board[i] != solution[i] {
            candidates.append(i)
        }
        guard let idx = candidates.first else { return }
        history.append(board)
        board[idx] = solution[idx]
        checkCompletion()
        save()
    }

    func checkCompletion() {
        isComplete = !board.contains(0) && board == solution
        if isComplete { stopTimer() }
    }

    func conflicts(at index: Int) -> Bool {
        let value = board[index]
        guard value != 0 else { return false }
        let row = index / 9
        let col = index % 9
        for i in 0..<81 where i != index && board[i] == value {
            let r = i / 9
            let c = i % 9
            if r == row || c == col || (r / 3 == row / 3 && c / 3 == col / 3) {
                return true
            }
        }
        return false
    }

    func wrongCount() -> Int {
        var count = 0
        for i in 0..<81 where puzzle[i] == 0 && board[i] != 0 && board[i] != solution[i] {
            count += 1
        }
        return count
    }

    // MARK: 计时
    func startTimer() {
        stopTimer()
        timer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
            guard let self = self else { return }
            self.elapsedSeconds += 1
        }
    }

    func stopTimer() {
        timer?.invalidate()
        timer = nil
    }

    deinit { stopTimer() }

    // MARK: 持久化
    func save() {
        let snap = SudokuSnapshot(puzzle: puzzle, board: board, solution: solution,
                                  difficulty: difficulty, mistakes: mistakes, elapsed: elapsedSeconds)
        if let data = try? JSONEncoder().encode(snap) {
            UserDefaults.standard.set(data, forKey: saveKey)
        }
    }

    func loadIfAvailable() {
        guard let data = UserDefaults.standard.data(forKey: saveKey),
              let snap = try? JSONDecoder().decode(SudokuSnapshot.self, from: data),
              snap.puzzle.count == 81, snap.board.count == 81, snap.solution.count == 81 else {
            newGame(difficulty: .easy)
            return
        }
        puzzle = snap.puzzle
        board = snap.board
        solution = snap.solution
        difficulty = snap.difficulty
        mistakes = snap.mistakes
        elapsedSeconds = snap.elapsed
        history = []
        selectedIndex = nil
        isComplete = (!board.contains(0) && board == solution)
        if !isComplete { startTimer() }
    }
}
