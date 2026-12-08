//  AudioScopeFeature.swift
//  DSHMobile · 多模态方向：实时音频示波器 / 频谱分析引擎（自包含，仅系统框架）
//
//  目标环境：Swift 5.9 / iOS 17+ / Xcode 16.4 / iPhoneOS18.5 SDK
//  - 不使用任何 iOS 26 专属 API，因此无需 compiler / availability 双保护分支。
//  - 只用 Foundation / AVFoundation / SwiftUI，不引入 Accelerate / AudioKit 等第三方。
//  - 频谱用 Goertzel 算法在 24 个对数间隔频点上做真 FFT 等效测量（非随机假数据）。
//  - 音频线程只做 PCM 拷贝；DSP 与 @Published 刷新全部在主线程 30fps 定时器上完成。
//  - 不依赖工程内任何自定义类型，可独立加入 target 编译。

import Foundation
import AVFoundation
import SwiftUI

// MARK: - 常量与时间格式

enum AudioScopeConfig {
    static let bandCount = 24
    static let waveformCount = 64
    static let analysisWindow = 1024          // 单次 Goertzel 最大样点数，限制每帧计算量
    static let maxBufferedSamples = 8192      // 音频线程缓冲上限，防止内存增长
    static let refreshRate: TimeInterval = 1.0 / 30.0
    static let maxSnapshots = 12
}

enum AudioScopeTime {
    static func text(_ seconds: TimeInterval) -> String {
        let t = max(0, seconds)
        let total = Int(t)
        let fraction = Int((t - floor(t)) * 100) % 100
        return String(format: "%02d:%02d.%02d", total / 60, total % 60, fraction)
    }
}

// MARK: - 每帧数据（值类型，便于冻结成快照）

struct AudioScopeFrame {
    var bands: [Float]            // 0...1，长度 = bandCount
    var waveform: [Float]         // -1...1，长度 = waveformCount
    var rms: Float
    var peak: Float
    var clipping: Bool
    var time: TimeInterval

    static var idle: AudioScopeFrame {
        AudioScopeFrame(bands: [Float](repeating: 0, count: AudioScopeConfig.bandCount),
                        waveform: [Float](repeating: 0, count: AudioScopeConfig.waveformCount),
                        rms: 0,
                        peak: 0,
                        clipping: false,
                        time: 0)
    }
}

/// 冻结帧。Identifiable，供 .sheet(item:) 使用，避免用裸 UUID 触发类型检查问题。
struct SpectrumSnapshot: Identifiable {
    let id: UUID
    let createdAt: Date
    let frame: AudioScopeFrame
    let label: String
}

// MARK: - Goertzel 频谱分析（无第三方依赖）

enum SpectrumAnalyzer {
    /// 对数间隔频点：60 Hz ~ min(12 kHz, 0.45 * 采样率)。
    static func frequencies(sampleRate: Float) -> [Float] {
        let low: Float = 60
        let high = min(Float(12000), sampleRate * 0.45)
        guard high > low else { return [Float](repeating: low, count: AudioScopeConfig.bandCount) }
        let ratio = high / low
        return (0..<AudioScopeConfig.bandCount).map { i in
            low * powf(ratio, Float(i) / Float(AudioScopeConfig.bandCount - 1))
        }
    }

    /// Hann 窗只算一次，所有频点复用。
    static func hannWindow(count: Int) -> [Float] {
        guard count > 1 else { return [Float](repeating: 1, count: max(0, count)) }
        return (0..<count).map { i in
            0.5 - 0.5 * cosf(2.0 * Float.pi * Float(i) / Float(count - 1))
        }
    }

    /// 返回归一化到 0...1 的 24 段谱能量。sensitivity 为线性增益（0.5 ~ 2.5）。
    static func bands(for samples: [Float], sampleRate: Float, sensitivity: Float) -> [Float] {
        let n = min(samples.count, AudioScopeConfig.analysisWindow)
        guard n > 8 else {
            return [Float](repeating: 0, count: AudioScopeConfig.bandCount)
        }
        let window = Array(samples.suffix(n))
        let weights = hannWindow(count: n)
        let freqs = frequencies(sampleRate: sampleRate)
        let nf = Float(n)

        var result = [Float](repeating: 0, count: AudioScopeConfig.bandCount)
        for (band, freq) in freqs.enumerated() {
            let omega = 2.0 * Float.pi * freq / sampleRate
            let coeff = 2.0 * cosf(omega)
            var prev1: Float = 0   // s(n-1)
            var prev2: Float = 0   // s(n-2)
            for i in 0..<n {
                let current = window[i] * weights[i] + coeff * prev1 - prev2
                prev2 = prev1
                prev1 = current
            }
            // Goertzel 二次型功率，除以 n^2 做尺度归一
            let power = max(0, (prev1 * prev1 + prev2 * prev2 - coeff * prev1 * prev2) / (nf * nf))
            let magnitude = sqrtf(power)                       // 满幅正弦约 0.5
            let db = 20.0 * log10f(magnitude + 1e-7)
            let normalized = (db + 60.0) / 60.0                // -60 dB -> 0, 0 dB -> 1
            result[band] = min(1, max(0, normalized * sensitivity))
        }
        return result
    }

    /// 从最新样本中等距取样，作为示波器波形；返回 -1...1。
    static func waveform(for samples: [Float]) -> [Float] {
        let n = min(samples.count, AudioScopeConfig.analysisWindow)
        guard n > 0 else {
            return [Float](repeating: 0, count: AudioScopeConfig.waveformCount)
        }
        let tail = samples.suffix(n)
        let count = AudioScopeConfig.waveformCount
        return (0..<count).map { i in
            let index = min(n - 1, (i * n) / count)
            return min(1, max(-1, tail[tail.index(tail.startIndex, offsetBy: index)]))
        }
    }

    static func rms(_ samples: [Float]) -> Float {
        guard !samples.isEmpty else { return 0 }
        var sum: Float = 0
        for x in samples { sum += x * x }
        return min(1, sqrtf(sum / Float(samples.count)))
    }

    static func peak(_ samples: [Float]) -> Float {
        var value: Float = 0
        for x in samples { value = max(value, abs(x)) }
        return min(1, value)
    }
}

// MARK: - 采集引擎

final class AudioScopeEngine: ObservableObject {
    @Published private(set) var frame = AudioScopeFrame.idle
    @Published private(set) var rmsHistory: [Float] = []
    @Published private(set) var snapshots: [SpectrumSnapshot] = []
    @Published private(set) var isRunning = false
    @Published private(set) var permissionGranted: Bool?
    @Published var errorMessage = ""
    @Published var sensitivity: Float = 1.0
    @Published var mode: Int = 0                    // 0 = 频谱, 1 = 波形
    @Published private(set) var elapsed: TimeInterval = 0
    @Published private(set) var peakHold: Float = 0

    private let captureEngine = AVAudioEngine()
    private let sampleLock = NSLock()
    private var pendingSamples: [Float] = []
    private var refreshTimer: Timer?
    private var hasTap = false
    private var sampleRate: Float = 48000
    private var startDate: Date?
    private var accumulatedTime: TimeInterval = 0
    private var snapshotOrdinal = 0

    deinit {
        refreshTimer?.invalidate()
        if hasTap { captureEngine.inputNode.removeTap(onBus: 0) }
        if captureEngine.isRunning { captureEngine.stop() }
    }

    // MARK: 权限

    func checkPermission() {
        switch AVAudioSession.sharedInstance().recordPermission {
        case .granted:
            permissionGranted = true
        case .denied:
            permissionGranted = false
        case .undetermined:
            permissionGranted = nil
        @unknown default:
            permissionGranted = nil
        }
    }

    private func requestPermissionIfNeeded(completion: @escaping (Bool) -> Void) {
        if permissionGranted == true {
            completion(true)
            return
        }
        // 系统回调不在主线程，显式切回主线程更新 @Published
        AVAudioSession.sharedInstance().requestRecordPermission { [weak self] granted in
            DispatchQueue.main.async {
                self?.permissionGranted = granted
                completion(granted)
            }
        }
    }

    // MARK: 开始 / 停止

    func start() {
        guard !isRunning else { return }
        requestPermissionIfNeeded { [weak self] granted in
            guard let self, !self.isRunning else { return }
            guard granted else {
                self.errorMessage = "麦克风权限未开启，请在系统设置中允许。"
                return
            }
            self.errorMessage = ""
            self.beginCapture()
        }
    }

    private func beginCapture() {
        let session = AVAudioSession.sharedInstance()
        do {
            try session.setCategory(.record, mode: .measurement, options: .duckOthers)
            try session.setActive(true, options: .notifyOthersOnDeactivation)
        } catch {
            errorMessage = "音频会话失败：\(error.localizedDescription)"
            return
        }

        let inputNode = captureEngine.inputNode
        let format = inputNode.outputFormat(forBus: 0)
        sampleRate = Float(format.sampleRate)

        if hasTap { inputNode.removeTap(onBus: 0) }
        sampleLock.lock()
        pendingSamples.removeAll(keepingCapacity: true)
        sampleLock.unlock()

        inputNode.installTap(onBus: 0, bufferSize: 2048, format: format) { [weak self] buffer, _ in
            guard let self else { return }
            // 音频线程只做最轻量的拷贝，不做 DSP、不碰 UI 状态
            guard let channelData = buffer.floatChannelData else { return }
            let count = Int(buffer.frameLength)
            // UnsafeBufferPointer 的 start 参数接受可选指针，兼容不同 SDK 中
            // floatChannelData 内层指针「可选 / 非可选」两种声明。
            let source = UnsafeBufferPointer<Float>(start: channelData[0], count: count)
            var mono = [Float](repeating: 0, count: count)
            for i in 0..<count { mono[i] = source[i] }

            self.sampleLock.lock()
            if self.pendingSamples.count > AudioScopeConfig.maxBufferedSamples {
                self.pendingSamples.removeFirst(count)
            }
            self.pendingSamples.append(contentsOf: mono)
            self.sampleLock.unlock()
        }
        hasTap = true

        do {
            captureEngine.prepare()
            try captureEngine.start()
        } catch {
            teardownAudio()
            errorMessage = "启动麦克风失败：\(error.localizedDescription)"
            return
        }

        accumulatedTime = 0
        startDate = Date()
        elapsed = 0
        isRunning = true
        startRefreshTimer()
    }

    func stop() {
        guard isRunning else { return }
        if let startDate {
            accumulatedTime += Date().timeIntervalSince(startDate)
            self.startDate = nil
        }
        elapsed = accumulatedTime
        isRunning = false
        refreshTimer?.invalidate()
        refreshTimer = nil
        teardownAudio()
    }

    private func teardownAudio() {
        if hasTap {
            captureEngine.inputNode.removeTap(onBus: 0)
            hasTap = false
        }
        if captureEngine.isRunning { captureEngine.stop() }
        sampleLock.lock()
        pendingSamples.removeAll(keepingCapacity: true)
        sampleLock.unlock()
    }

    // MARK: 30fps 刷新（主线程）

    private func startRefreshTimer() {
        refreshTimer?.invalidate()
        let timer = Timer.scheduledTimer(withTimeInterval: AudioScopeConfig.refreshRate,
                                         repeats: true) { [weak self] _ in
            self?.refreshFrame()
        }
        RunLoop.main.add(timer, forMode: .common)
        refreshTimer = timer
    }

    private func refreshFrame() {
        guard isRunning else { return }

        sampleLock.lock()
        let samples = pendingSamples
        pendingSamples.removeAll(keepingCapacity: true)
        sampleLock.unlock()
        guard !samples.isEmpty else { return }

        let level = SpectrumAnalyzer.rms(samples)
        let top = SpectrumAnalyzer.peak(samples)
        let newFrame = AudioScopeFrame(bands: SpectrumAnalyzer.bands(for: samples,
                                                                    sampleRate: sampleRate,
                                                                    sensitivity: sensitivity),
                                       waveform: SpectrumAnalyzer.waveform(for: samples),
                                       rms: level,
                                       peak: top,
                                       clipping: top >= 0.98,
                                       time: Date().timeIntervalSinceReferenceDate)
        frame = newFrame
        peakHold = max(top, peakHold * 0.96)
        rmsHistory.append(level)
        if rmsHistory.count > 150 { rmsHistory.removeFirst(rmsHistory.count - 150) }
        if let startDate { elapsed = accumulatedTime + Date().timeIntervalSince(startDate) }
    }

    // MARK: 冻结帧管理

    func freezeSnapshot() {
        guard isRunning else { return }
        snapshotOrdinal += 1
        let snapshot = SpectrumSnapshot(id: UUID(),
                                        createdAt: Date(),
                                        frame: frame,
                                        label: "第 \(snapshotOrdinal) 帧 · \(AudioScopeTime.text(elapsed))")
        snapshots.append(snapshot)
        if snapshots.count > AudioScopeConfig.maxSnapshots { snapshots.removeFirst() }
    }

    func removeSnapshot(_ snapshot: SpectrumSnapshot) {
        snapshots.removeAll { $0.id == snapshot.id }
    }

    func clearSnapshots() {
        snapshots.removeAll()
        snapshotOrdinal = 0
    }
}
