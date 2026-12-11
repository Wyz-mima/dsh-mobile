import Foundation

// MARK: - 模型（统一 SQLDojo 前缀，避免顶层符号冲突）

enum SQLDojoValue: Hashable {
    case int(Int)
    case text(String)
    var display: String {
        switch self { case .int(let v): return "\(v)"; case .text(let v): return v }
    }
}
struct SQLDojoColumn: Identifiable, Hashable { let id: String; let name: String }
struct SQLDojoTable: Identifiable, Hashable { let id: String; let name: String; let columns: [SQLDojoColumn]; let rows: [[SQLDojoValue]] }
struct SQLDojoChallenge: Identifiable, Hashable { let id: String; let title: String; let prompt: String; let table: String; let hint: String; let sampleAnswer: String }
struct SQLDojoSavedQuery: Identifiable, Codable, Hashable { let id: String; let sql: String; let challengeID: String; let createdAt: Double }
struct SQLDojoQueryResult: Identifiable {
    let id = UUID()
    let columns: [String]; let rows: [[String]]; let executedSQL: String; let isSuccess: Bool; let message: String; let elapsedMs: Int
}
private struct SQLDojoCondition { let columnIndex: Int; let op: String; let value: SQLDojoValue }
private struct SQLDojoPersisted: Codable { var completedIDs: [String]; var savedQueries: [SQLDojoSavedQuery] }

@MainActor
final class SQLDojoCore: ObservableObject {
    @Published var selectedChallengeID: String
    @Published var sqlText: String
    @Published var result: SQLDojoQueryResult?
    @Published var completedIDs: [String]
    @Published var savedQueries: [SQLDojoSavedQuery]
    @Published var aiExplanation: String
    @Published var isLoadingAI: Bool
    @Published var aiVisible: Bool
    let tables: [SQLDojoTable]
    let challenges: [SQLDojoChallenge]

    private let storeKey = "SQLDojo.persist.v1"
    private static let condRegex = try! NSRegularExpression(pattern: "^\\s*(\\w+)\\s*(>=|<=|!=|<>|=|>|<)\\s*(.+?)\\s*$")
    private static let andRegex = try! NSRegularExpression(pattern: "\\s+and\\s+", options: .caseInsensitive)
    private static let selectRegex = try! NSRegularExpression(pattern: "^select\\s+(.+?)\\s+from\\s+(\\w+)(?:\\s+where\\s+(.+?))?(?:\\s+order\\s+by\\s+(\\w+)(?:\\s+(asc|desc))?)?(?:\\s+limit\\s+(\\d+))?$", options: .caseInsensitive)

    init() {
        let p = Self.readPersisted()
        completedIDs = p.completedIDs; savedQueries = p.savedQueries
        selectedChallengeID = "c1"; sqlText = ""; result = nil
        aiExplanation = ""; isLoadingAI = false; aiVisible = false
        tables = Self.makeTables(); challenges = Self.makeChallenges()
    }
    var currentChallenge: SQLDojoChallenge? { challenges.first { $0.id == selectedChallengeID } }
    func isCompleted(_ id: String) -> Bool { completedIDs.contains(id) }

    func selectChallenge(_ id: String) {
        selectedChallengeID = id
        sqlText = savedQueries.first { $0.challengeID == id }?.sql ?? ""
        result = nil; aiExplanation = ""; aiVisible = false
    }
    func runQuery() {
        let r = execute(sqlText); result = r
        guard r.isSuccess, let c = currentChallenge, isCorrect(sqlText, for: c) else { return }
        if !completedIDs.contains(c.id) { completedIDs.append(c.id); persist() }
    }
    func saveCurrentQuery() {
        let q = sqlText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty else { return }
        let item = SQLDojoSavedQuery(id: UUID().uuidString, sql: q, challengeID: selectedChallengeID, createdAt: Date().timeIntervalSince1970)
        savedQueries.insert(item, at: 0)
        if savedQueries.count > 30 { savedQueries = Array(savedQueries.prefix(30)) }
        persist()
    }
    func loadSavedQuery(_ item: SQLDojoSavedQuery) {
        selectedChallengeID = item.challengeID; sqlText = item.sql; result = nil; aiVisible = false
    }
    func deleteSavedQuery(_ id: String) { savedQueries.removeAll { $0.id == id }; persist() }

    // MARK: AI 讲解（失败降级为本地规则讲解）
    func requestAIExplanation() async {
        let q = sqlText.trimmingCharacters(in: .whitespacesAndNewlines)
        aiVisible = true
        guard !q.isEmpty else { aiExplanation = "先在编辑器里写一条 SQL，再点「AI 讲解」。"; return }
        isLoadingAI = true
        defer { isLoadingAI = false }
        let prompt = "你是资深 SQL 老师。请用中文简明讲解下面这条 SQL 的用途与执行顺序，并给出 1 条优化或注意事项，控制在 150 字以内。\nSQL:\n\(q)"
        let body: [String: Any] = ["model": "free-ai", "messages": [["role": "user", "content": prompt]], "temperature": 0.3]
        guard let url = URL(string: "https://api.apisfreellm.com/v1/chat/completions") else { aiExplanation = Self.localExplanation(for: q); return }
        var request = URLRequest(url: url)
        request.httpMethod = "POST"; request.timeoutInterval = 12
        request.setValue("Bearer free", forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try? JSONSerialization.data(withJSONObject: body)
        do {
            let (data, _) = try await URLSession.shared.data(for: request)
            let json = try JSONSerialization.jsonObject(with: data) as? [String: Any]
            let choices = json?["choices"] as? [[String: Any]]
            let content = ((choices?.first?["message"] as? [String: Any])?["content"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            aiExplanation = content.isEmpty ? Self.localExplanation(for: q) : content
        } catch { aiExplanation = Self.localExplanation(for: q) }
    }
    private static func localExplanation(for sql: String) -> String {
        let s = sql.lowercased()
        var parts = ["这条语句从数据表检索记录"]
        if s.contains("where") { parts.append("先用 WHERE 按条件筛选行") }
        if s.contains("order by") { parts.append("再按 ORDER BY 排序") }
        if s.contains("limit") { parts.append("最后用 LIMIT 限制返回行数") }
        if s.contains("count(") { parts.append("并使用 COUNT 做计数聚合") }
        return parts.joined(separator: "，") + "。（离线讲解：网络不可用，已用本地规则生成。）"
    }

    // MARK: 迷你 SQL SELECT 引擎
    func execute(_ raw: String) -> SQLDojoQueryResult {
        let started = Date()
        var sql = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if sql.hasSuffix(";") { sql.removeLast() }
        sql = sql.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !sql.isEmpty else { return fail("请输入一条 SQL 语句。", sql: raw) }
        let full = NSRange(location: 0, length: (sql as NSString).length)
        guard let match = Self.selectRegex.firstMatch(in: sql, range: full) else {
            return fail("语法暂不支持：请使用 SELECT 列 FROM 表名 [WHERE ...] [ORDER BY ...] [LIMIT n]。", sql: raw)
        }
        let selectRaw = (group(1, in: sql, match: match) ?? "*").trimmingCharacters(in: .whitespacesAndNewlines)
        let tableName = group(2, in: sql, match: match) ?? ""
        guard let table = tables.first(where: { $0.name.lowercased() == tableName.lowercased() }) else {
            return fail("未知数据表：\(tableName)。可用表：\(tables.map { $0.name }.joined(separator: ", "))。", sql: raw)
        }
        var conditions: [SQLDojoCondition] = []
        if let clause = group(3, in: sql, match: match) {
            for text in Self.splitConditions(clause) {
                let ns = NSRange(location: 0, length: (text as NSString).length)
                guard let cm = Self.condRegex.firstMatch(in: text, range: ns) else { return fail("WHERE 条件格式有误：\(text)", sql: raw) }
                let colName = group(1, in: text, match: cm) ?? ""
                let op = group(2, in: text, match: cm) ?? "="
                let valRaw = group(3, in: text, match: cm) ?? ""
                guard let ci = table.columns.firstIndex(where: { $0.name.lowercased() == colName.lowercased() }) else { return fail("未知列：\(colName)", sql: raw) }
                conditions.append(SQLDojoCondition(columnIndex: ci, op: op, value: Self.parseValue(valRaw)))
            }
        }
        var orderIndex: Int?
        var descending = false
        if let orderName = group(4, in: sql, match: match) {
            guard let oi = table.columns.firstIndex(where: { $0.name.lowercased() == orderName.lowercased() }) else { return fail("ORDER BY 未知列：\(orderName)", sql: raw) }
            orderIndex = oi; descending = (group(5, in: sql, match: match)?.lowercased() == "desc")
        }
        var selectedIndexes: [Int] = []
        let lowerSelect = selectRaw.lowercased().trimmingCharacters(in: .whitespaces)
        let isCount = lowerSelect.hasPrefix("count(") && lowerSelect.hasSuffix(")")
        if !isCount {
            let names: [String] = selectRaw == "*" ? table.columns.map { $0.name } : selectRaw.split(separator: ",").map { String($0).trimmingCharacters(in: .whitespaces) }
            for name in names where !name.isEmpty {
                guard let ci = table.columns.firstIndex(where: { $0.name.lowercased() == name.lowercased() }) else { return fail("SELECT 未知列：\(name)", sql: raw) }
                selectedIndexes.append(ci)
            }
            guard !selectedIndexes.isEmpty else { return fail("SELECT 列表为空。", sql: raw) }
        }
        var picked = table.rows.indices.filter { idx in conditions.allSatisfy { self.matches($0, row: table.rows[idx]) } }
        if let oi = orderIndex {
            picked.sort { a, b in
                let c = Self.compare(table.rows[a][oi], table.rows[b][oi])
                return descending ? c == .orderedDescending : c == .orderedAscending
            }
        }
        if let limitRaw = group(6, in: sql, match: match), let n = Int(limitRaw) { picked = Array(picked.prefix(max(0, n))) }
        let cols: [String]; let rows: [[String]]
        if isCount {
            cols = [selectRaw.trimmingCharacters(in: .whitespaces)]; rows = [["\(picked.count)"]]
        } else {
            cols = selectedIndexes.map { table.columns[$0].name }
            rows = picked.map { r in selectedIndexes.map { table.rows[r][$0].display } }
        }
        let ms = max(0, Int(Date().timeIntervalSince(started) * 1000))
        return SQLDojoQueryResult(columns: cols, rows: rows, executedSQL: sql, isSuccess: true, message: "执行成功，返回 \(rows.count) 行。", elapsedMs: ms)
    }

    func isCorrect(_ sql: String, for challenge: SQLDojoChallenge) -> Bool {
        let a = execute(sql); let b = execute(challenge.sampleAnswer)
        guard a.isSuccess, b.isSuccess else { return false }
        return normalize(a) == normalize(b)
    }
    private func normalize(_ r: SQLDojoQueryResult) -> String {
        r.columns.joined(separator: "|") + "::" + r.rows.map { $0.joined(separator: "|") }.joined(separator: ";")
    }

    // MARK: 引擎辅助
    private func fail(_ message: String, sql: String) -> SQLDojoQueryResult {
        SQLDojoQueryResult(columns: [], rows: [], executedSQL: sql, isSuccess: false, message: message, elapsedMs: 0)
    }
    private func group(_ index: Int, in text: String, match: NSTextCheckingResult) -> String? {
        let r = match.range(at: index)
        guard r.location != NSNotFound, let range = Range(r, in: text) else { return nil }
        return String(text[range])
    }
    private static func splitConditions(_ clause: String) -> [String] {
        var result: [String] = []; var last = clause.startIndex
        andRegex.enumerateMatches(in: clause, range: NSRange(location: 0, length: (clause as NSString).length)) { m, _, _ in
            guard let m = m, let r = Range(m.range, in: clause) else { return }
            result.append(String(clause[last..<r.lowerBound]).trimmingCharacters(in: .whitespaces)); last = r.upperBound
        }
        result.append(String(clause[last...]).trimmingCharacters(in: .whitespaces))
        return result.filter { !$0.isEmpty }
    }
    private static func parseValue(_ raw: String) -> SQLDojoValue {
        var v = raw.trimmingCharacters(in: .whitespaces)
        if v.count >= 2, (v.hasPrefix("'") && v.hasSuffix("'")) || (v.hasPrefix("\"") && v.hasSuffix("\"")) { v = String(v.dropFirst().dropLast()) }
        return Int(v).map { SQLDojoValue.int($0) } ?? .text(v)
    }
    private func matches(_ cond: SQLDojoCondition, row: [SQLDojoValue]) -> Bool {
        let v = row[cond.columnIndex]
        switch cond.op {
        case "=": return v == cond.value
        case "!=", "<>": return v != cond.value
        case ">", "<", ">=", "<=":
            switch (v, cond.value) {
            case (.int(let a), .int(let b)): return Self.compareNum(a, b, cond.op)
            case (.text(let a), .text(let b)): return Self.compareText(a, b, cond.op)
            default: return Self.compareText(v.display, cond.value.display, cond.op)
            }
        default: return false
        }
    }
    private static func compareNum(_ a: Int, _ b: Int, _ op: String) -> Bool {
        switch op { case ">": return a > b; case "<": return a < b; case ">=": return a >= b; default: return a <= b }
    }
    private static func compareText(_ a: String, _ b: String, _ op: String) -> Bool {
        switch op { case ">": return a > b; case "<": return a < b; case ">=": return a >= b; default: return a <= b }
    }
    private static func compare(_ a: SQLDojoValue, _ b: SQLDojoValue) -> ComparisonResult {
        switch (a, b) {
        case (.int(let x), .int(let y)): return x == y ? .orderedSame : (x < y ? .orderedAscending : .orderedDescending)
        default:
            let x = a.display, y = b.display
            return x == y ? .orderedSame : (x < y ? .orderedAscending : .orderedDescending)
        }
    }

    // MARK: 持久化（损坏数据优雅降级）
    private static func readPersisted() -> SQLDojoPersisted {
        guard let data = UserDefaults.standard.data(forKey: "SQLDojo.persist.v1"),
              let decoded = try? JSONDecoder().decode(SQLDojoPersisted.self, from: data) else {
            return SQLDojoPersisted(completedIDs: [], savedQueries: [])
        }
        return decoded
    }
    private func persist() {
        let p = SQLDojoPersisted(completedIDs: completedIDs, savedQueries: savedQueries)
        if let data = try? JSONEncoder().encode(p) { UserDefaults.standard.set(data, forKey: storeKey) }
    }

    // MARK: 内置示例数据
    private static func makeTables() -> [SQLDojoTable] {
        let uc: [SQLDojoColumn] = [SQLDojoColumn(id: "u_id", name: "id"), SQLDojoColumn(id: "u_name", name: "name"), SQLDojoColumn(id: "u_city", name: "city"), SQLDojoColumn(id: "u_age", name: "age"), SQLDojoColumn(id: "u_score", name: "score")]
        let oc: [SQLDojoColumn] = [SQLDojoColumn(id: "o_id", name: "id"), SQLDojoColumn(id: "o_uid", name: "user_id"), SQLDojoColumn(id: "o_amount", name: "amount"), SQLDojoColumn(id: "o_status", name: "status"), SQLDojoColumn(id: "o_item", name: "item")]
        let ur: [[SQLDojoValue]] = [
            [.int(1), .text("Alice"), .text("Beijing"), .int(23), .int(88)], [.int(2), .text("Bob"), .text("Shanghai"), .int(31), .int(72)],
            [.int(3), .text("Cindy"), .text("Shenzhen"), .int(25), .int(95)], [.int(4), .text("David"), .text("Beijing"), .int(40), .int(63)],
            [.int(5), .text("Eva"), .text("Hangzhou"), .int(28), .int(81)], [.int(6), .text("Frank"), .text("Shanghai"), .int(22), .int(90)]
        ]
        let orRows: [[SQLDojoValue]] = [
            [.int(101), .int(1), .int(299), .text("paid"), .text("Keyboard")], [.int(102), .int(2), .int(120), .text("paid"), .text("Mouse")],
            [.int(103), .int(3), .int(899), .text("pending"), .text("Monitor")], [.int(104), .int(1), .int(59), .text("paid"), .text("Cable")],
            [.int(105), .int(5), .int(450), .text("paid"), .text("Desk")], [.int(106), .int(4), .int(70), .text("canceled"), .text("Lamp")]
        ]
        return [SQLDojoTable(id: "users", name: "users", columns: uc, rows: ur), SQLDojoTable(id: "orders", name: "orders", columns: oc, rows: orRows)]
    }
    private static func makeChallenges() -> [SQLDojoChallenge] {
        [
            SQLDojoChallenge(id: "c1", title: "1. 检索全部", prompt: "查询 users 表的所有列、所有行。", table: "users", hint: "用 * 代表所有列：SELECT * FROM 表名", sampleAnswer: "SELECT * FROM users"),
            SQLDojoChallenge(id: "c2", title: "2. 选择指定列", prompt: "只查询 name 和 score 两列。", table: "users", hint: "列名用逗号分隔：SELECT 列1, 列2 FROM ...", sampleAnswer: "SELECT name, score FROM users"),
            SQLDojoChallenge(id: "c3", title: "3. 条件与排序", prompt: "查询 score 大于 80 的 name、score，并按 score 降序排列。", table: "users", hint: "WHERE score > 80 ORDER BY score DESC", sampleAnswer: "SELECT name, score FROM users WHERE score > 80 ORDER BY score DESC"),
            SQLDojoChallenge(id: "c4", title: "4. 文本筛选", prompt: "查询 city 为 Beijing 的用户 name、age。", table: "users", hint: "文本值用单引号：WHERE city = 'Beijing'", sampleAnswer: "SELECT name, age FROM users WHERE city = 'Beijing'"),
            SQLDojoChallenge(id: "c5", title: "5. 取前 N 行", prompt: "查询 orders 的 id、amount，按 amount 降序取前 3 行。", table: "orders", hint: "ORDER BY amount DESC LIMIT 3", sampleAnswer: "SELECT id, amount FROM orders ORDER BY amount DESC LIMIT 3"),
            SQLDojoChallenge(id: "c6", title: "6. 计数聚合", prompt: "统计 users 表一共有多少行。", table: "users", hint: "SELECT count(*) FROM 表名", sampleAnswer: "SELECT count(*) FROM users")
        ]
    }
}
