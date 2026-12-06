//
//  StateSnapshot.swift
//  DSHMobile
//
//  会话状态定期快照：Codable + 先写 .tmp 再原子替换（并保留上一版备份）。
//  每次写入同时刷新 CrashGuard 的 C 缓冲，使崩溃瞬间的紧急快照保持新鲜。
//
//  Swift 5.9 / iOS 17+。落地时复制到 Services/StateSnapshot.swift 并登记 Package.swift sources。
//

import Foundation

struct StateSnapshot: Codable {
    static let currentVersion = 1

    var version: Int
    var savedAt: Date
    var sessions: [ChatSession]
    var currentID: UUID
    var settings: AppSettings?
}

final class StateSnapshotStore {
    static let shared = StateSnapshotStore()

    private let fileManager = FileManager.default
    private let directory: URL
    let snapshotURL: URL
    private let tmpURL: URL
    private let backupName: String
    private let writeQueue = DispatchQueue(label: "dsh.state.snapshot", qos: .utility)
    private let encoder = JSONEncoder()
    private let decoder = JSONDecoder()
    private let interval: TimeInterval
    private var timer: Timer?
    private weak var vm: ChatViewModel?

    init(interval: TimeInterval = 30) {
        self.interval = interval
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        let dir = base.appendingPathComponent("dsh_snapshots", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        self.directory = dir
        self.snapshotURL = dir.appendingPathComponent("state_snapshot.json")
        self.tmpURL = dir.appendingPathComponent("state_snapshot.json.tmp")
        self.backupName = "state_snapshot.backup.json"
        if #available(iOS 15.0, *) {
            encoder.outputFormatting = [.sortedKeys]
        }
    }

    /// App 进入前台时启动 30 秒定时快照（RunLoop.main，访问 vm 无需切线程）。
    func start(vm: ChatViewModel) {
        stop()
        self.vm = vm
        let t = Timer(timeInterval: interval, repeats: true) { [weak self] _ in
            self?.capture()
        }
        t.tolerance = 5
        RunLoop.main.add(t, forMode: .common)
        timer = t
        capture()
    }

    func stop() {
        timer?.invalidate()
        timer = nil
        vm = nil
    }

    /// 每次 saveSessions() 后调用，做到"消息变化即快照"；正常路径同步抓状态、异步落盘。
    func record(_ vm: ChatViewModel) {
        self.vm = vm
        capture()
    }

    /// 读取上次成功写入的完整快照（解码失败返回 nil，不影响正常存档）。
    func load() -> StateSnapshot? {
        guard let data = try? Data(contentsOf: snapshotURL) else { return nil }
        return try? decoder.decode(StateSnapshot.self, from: data)
    }

    // MARK: - 内部

    private func capture() {
        guard let vm else { return }
        let snapshot = StateSnapshot(version: StateSnapshot.currentVersion,
                                     savedAt: Date(),
                                     sessions: vm.sessions,
                                     currentID: vm.currentID,
                                     settings: vm.settings)
        guard let data = try? encoder.encode(snapshot) else { return }
        // 崩溃兜底缓冲与快照同步刷新（读 UserDefaults 中的正常存档原文）
        CrashGuard.stageCurrentState()
        writeQueue.async { [weak self] in
            self?.writeAtomically(data)
        }
    }

    private func writeAtomically(_ data: Data) {
        do {
            // 1) 先写同目录 .tmp（同卷才能原子 rename）
            try data.write(to: tmpURL, options: [.completeFileProtection])
            try? fileManager.setAttributes([.protectionKey: FileProtectionType.complete],
                                           ofItemAtPath: tmpURL.path)
            // 2) 原子替换 target，并把上一版留作备份；任一步失败 tmp 会被清理，target 永不半截
            if fileManager.fileExists(atPath: snapshotURL.path) {
                _ = try fileManager.replaceItemAt(snapshotURL,
                                                  withItemAt: tmpURL,
                                                  backupItemName: backupName,
                                                  options: [])
            } else {
                try fileManager.moveItem(at: tmpURL, to: snapshotURL)
            }
        } catch {
            try? fileManager.removeItem(at: tmpURL)
        }
    }
}
