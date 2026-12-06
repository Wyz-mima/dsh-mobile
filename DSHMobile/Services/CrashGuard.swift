//
//  CrashGuard.swift
//  DSHMobile
//
//  崩溃兜底：捕获 SIGABRT / SIGSEGV / SIGBUS / SIGFPE 与未捕获 NSException。
//  崩溃瞬间把"最近一次 UserDefaults 会话快照"写到独立紧急文件（不覆盖正常存档）。
//  signal handler 内只做 async-signal-safe 操作：open / write / close / signal / raise / _exit。
//
//  Swift 5.9 / iOS 17+。落地时复制到 Services/CrashGuard.swift 并登记 Package.swift sources。
//

import Foundation
import Darwin

// MARK: - 供 signal handler 访问的 C 风格全局
// 注意：这里只用平凡值类型（指针 / Int / Int32），不碰 ARC 对象、锁、Foundation。

/// 双缓冲：写入线程只写非活动槽，handler 只读活动槽；发布发生在写完之后。
private let dshSlotCapacity = 4 * 1024 * 1024     // 单槽上限 4 MiB，够存完整会话 JSON
private var dshSlot0: UnsafeMutableRawPointer?
private var dshSlot1: UnsafeMutableRawPointer?
private var dshLen0: Int = 0
private var dshLen1: Int = 0
private var dshActiveSlot: Int32 = 0
private var dshPathC: UnsafeMutablePointer<CChar>?
private var dshInstalled = false

private let dshEmergencyMagic: UInt32 = 0x44534850  // "DSHP"
private let dshEmergencyHeader: StaticString = "DSH_EMERGENCY_V1\n"

// MARK: - async-signal-safe 小工具

@inline(__always)
private func dshWriteAll(_ fd: Int32, _ src: UnsafeRawPointer, _ n: Int) {
    var left = n
    var p = src
    while left > 0 {
        let written = write(fd, p, left)
        if written <= 0 { return }
        p = p.advanced(by: written)
        left -= written
    }
}

@inline(__always)
private func dshPutBE32(_ dst: UnsafeMutableRawPointer, _ offset: Int, _ value: UInt32) {
    var be = value.bigEndian
    withUnsafeBytes(of: &be) { buf in
        memcpy(dst.advanced(by: offset), buf.baseAddress!, 4)
    }
}

/// 绝不调用 Swift 字符串插值 / print / UserDefaults / JSONEncoder / ObjC。
@inline(never)
private func dshSignalHandler(_ sig: Int32) {
    let slot = dshActiveSlot == 1 ? 1 : 0
    let payload = slot == 1 ? dshSlot1 : dshSlot0
    let length = slot == 1 ? dshLen1 : dshLen0

    let fd: Int32
    if let path = dshPathC {
        fd = open(path, O_WRONLY | O_CREAT | O_TRUNC, mode_t(0o600))
    } else {
        fd = -1
    }

    if fd >= 0 {
        // 1) 文本头（StaticString 走 UTF8 buffer，不分配堆内存）
        dshEmergencyHeader.withUTF8Buffer { buf in
            if let base = buf.baseAddress { dshWriteAll(fd, base, buf.length) }
        }
        // 2) 触发信号（4 字节大端）
        var sigBE = UInt32(bitPattern: sig).bigEndian
        withUnsafeBytes(of: &sigBE) { buf in
            if let base = buf.baseAddress { dshWriteAll(fd, base, 4) }
        }
        // 3) 预序列化的会话快照原文
        if let p = payload, length > 0 { dshWriteAll(fd, p, length) }
        close(fd)
    }

    // 交回默认处理，保证系统生成正式 crash report（MetricKit 可收集）
    signal(sig, SIG_DFL)
    raise(sig)
    _exit(1)
}

private func dshUncaughtExceptionHandler(_ exception: NSException) {
    _ = exception                 // 不读取 reason/userInfo：崩溃路径上尽量少做事
    dshSignalHandler(SIGABRT)
}

// MARK: - 对外 API

public enum CrashGuard {

    /// 检测到的一次可恢复崩溃快照。
    public struct RecoveryPayload {
        public let signal: Int32
        public let sessionsData: Data
        public let settingsData: Data?
        public let pendingData: Data?
        public let queueData: Data?
        public let sessionCount: Int
    }

    /// 紧急快照独立文件，存放于 Application Support（不会被 Caches 清理）。
    public static var emergencyURL: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        return base.appendingPathComponent("dsh_recovery", isDirectory: true)
                    .appendingPathComponent("dsh_emergency_snapshot.bin")
    }

    private static var pending: RecoveryPayload?

    /// 安装处理器。必须在 App 启动最早期调用一次（推荐 DSHMobileApp.init()）。
    public static func install() {
        guard !dshInstalled else { return }
        dshInstalled = true

        let url = emergencyURL
        try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(),
                                                 withIntermediateDirectories: true)
        // 缓冲区只分配一次；install 先于 signal handler 安装，避免 handler 内首次初始化全局。
        if dshSlot0 == nil { dshSlot0 = UnsafeMutableRawPointer.allocate(byteCount: dshSlotCapacity, alignment: 16) }
        if dshSlot1 == nil { dshSlot1 = UnsafeMutableRawPointer.allocate(byteCount: dshSlotCapacity, alignment: 16) }
        if dshPathC == nil { dshPathC = strdup(url.path) }

        // 用当前 UserDefaults 内容预热快照，保证"刚启动就崩"也有东西可写。
        stageCurrentState()

        for sig in [SIGABRT, SIGSEGV, SIGBUS, SIGFPE] {
            _ = signal(sig, dshSignalHandler)
        }
        NSSetUncaughtExceptionHandler(dshUncaughtExceptionHandler)
    }

    /// 重新读取 UserDefaults 并刷新 C 缓冲区。每次 saveSessions / 定时快照后调用。
    /// 这里可以用 Foundation（正常运行路径）；signal handler 只消费最终结果。
    public static func stageCurrentState() {
        let ud = UserDefaults.standard
        var entries: [(String, Data)] = []
        if let d = ud.data(forKey: "dsh_sessions") { entries.append(("dsh_sessions", d)) }
        if let d = ud.data(forKey: "dsh_settings")  { entries.append(("dsh_settings", d)) }
        if let d = ud.data(forKey: "dsh_pending")   { entries.append(("dsh_pending", d)) }
        if let d = ud.data(forKey: "dsh_queue")     { entries.append(("dsh_queue", d)) }
        guard !entries.isEmpty else { return }

        var total = 8                                   // magic + entry count
        for (k, v) in entries { total += 8 + k.utf8.count + v.count }
        guard total <= dshSlotCapacity else { return }   // 超大会话保留上一版快照

        let slot = dshActiveSlot == 0 ? 1 : 0            // 写非活动槽
        guard let dst = (slot == 0 ? dshSlot0 : dshSlot1) else { return }

        var offset = 0
        func put32(_ v: UInt32) { dshPutBE32(dst, offset, v); offset += 4 }

        put32(dshEmergencyMagic)
        put32(UInt32(entries.count))
        for (key, value) in entries {
            put32(UInt32(key.utf8.count))
            key.withCString { memcpy(dst.advanced(by: offset), $0, key.utf8.count) }
            offset += key.utf8.count
            put32(UInt32(value.count))
            value.withUnsafeBytes { memcpy(dst.advanced(by: offset), $0.baseAddress!, value.count) }
            offset += value.count
        }

        // 先写长度，最后切换活动槽；handler 只会看到完整的一版。
        if slot == 0 { dshLen0 = offset } else { dshLen1 = offset }
        dshActiveSlot = Int32(slot)
    }

    /// 启动检测：返回 true 表示检测到有效紧急快照，调用方应弹出恢复提示。
    /// 只检测并存起 payload，不自动覆盖 UserDefaults。
    @discardableResult
    public static func checkAndOfferRecovery() -> Bool {
        let url = emergencyURL
        guard FileManager.default.fileExists(atPath: url.path),
              let data = try? Data(contentsOf: url) else { return false }
        guard let parsed = parseEmergency(data) else {
            quarantine(url)          // 坏文件隔离，避免每次启动都误报
            return false
        }
        pending = parsed
        return true
    }

    /// 用户点"恢复"时调用：把紧急快照会话写回 ViewModel（并落回正常存档）。
    @discardableResult
    public static func restore(into vm: ChatViewModel) -> Bool {
        guard let p = pending,
              let sessions = try? JSONDecoder().decode([ChatSession].self, from: p.sessionsData),
              !sessions.isEmpty else {
            clearSnapshot()
            return false
        }
        vm.sessions = sessions
        vm.currentID = sessions.contains(where: { $0.id == vm.currentID }) ? vm.currentID : sessions[0].id
        vm.saveSessions()
        if let d = p.settingsData, let s = try? JSONDecoder().decode(AppSettings.self, from: d) {
            vm.settings = s
            vm.saveCfg()
        }
        if let d = p.queueData, let q = try? JSONDecoder().decode([QueueItem].self, from: d) {
            vm.queue = q
        }
        clearSnapshot()
        return true
    }

    /// 用户点"丢弃"或恢复成功后调用：删除紧急快照文件。
    public static func clearSnapshot() {
        pending = nil
        try? FileManager.default.removeItem(at: emergencyURL)
    }

    // MARK: - 解析（只在正常启动路径运行，可用 Foundation）

    private static func readBE32(_ b: [UInt8], _ i: inout Int) -> UInt32 {
        let v = (UInt32(b[i]) << 24) | (UInt32(b[i + 1]) << 16) |
                (UInt32(b[i + 2]) << 8) | UInt32(b[i + 3])
        i += 4
        return v
    }

    private static func readBlob(_ b: [UInt8], _ i: inout Int) -> [UInt8]? {
        guard i + 4 <= b.count else { return nil }
        let n = Int(readBE32(b, &i))
        guard n <= b.count - i else { return nil }
        let out = Array(b[i..<(i + n)])
        i += n
        return out
    }

    private static func parseEmergency(_ data: Data) -> RecoveryPayload? {
        let bytes = [UInt8](data)
        let header = Array("DSH_EMERGENCY_V1\n".utf8)
        guard bytes.count >= header.count + 12 else { return nil }
        for i in 0..<header.count where bytes[i] != header[i] { return nil }

        var idx = header.count
        let sig = Int32(bitPattern: readBE32(bytes, &idx))
        guard readBE32(bytes, &idx) == dshEmergencyMagic else { return nil }
        let count = Int(readBE32(bytes, &idx))
        guard count > 0, count <= 16, idx + 8 <= bytes.count else { return nil }

        var sessions: Data?
        var settings: Data?
        var pendingData: Data?
        var queue: Data?
        for _ in 0..<count {
            guard idx + 8 <= bytes.count,
                  let keyBytes = readBlob(bytes, &idx),
                  let valBytes = readBlob(bytes, &idx) else { return nil }
            switch String(decoding: keyBytes, as: UTF8.self) {
            case "dsh_sessions": sessions = Data(valBytes)
            case "dsh_settings":  settings = Data(valBytes)
            case "dsh_pending":   pendingData = Data(valBytes)
            case "dsh_queue":     queue = Data(valBytes)
            default: break
            }
        }
        guard let s = sessions else { return nil }
        let n = (try? JSONDecoder().decode([ChatSession].self, from: s))?.count ?? 0
        return RecoveryPayload(signal: sig, sessionsData: s, settingsData: settings,
                               pendingData: pendingData, queueData: queue, sessionCount: n)
    }

    private static func quarantine(_ url: URL) {
        let bad = url.deletingLastPathComponent()
                     .appendingPathComponent("dsh_emergency_snapshot.corrupt.bin")
        try? FileManager.default.removeItem(at: bad)
        try? FileManager.default.moveItem(at: url, to: bad)
    }
}
