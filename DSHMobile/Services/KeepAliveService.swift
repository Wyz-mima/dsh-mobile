import Foundation
import AVFoundation
import BackgroundTasks
import UIKit

// iOS 原生后台保活：静音音频（伪装成音视频）+ 后台任务 + 关闭休眠
// 这是原生 App 相对 PWA 的核心优势：系统级后台音频权限真能续命。
final class KeepAliveService: ObservableObject {
    static let shared = KeepAliveService()
    @Published var isActive = false
    private var audioPlayer: AVAudioPlayer?
    private var silenceData: Data?

    private init() {}

    func start() {
        guard !isActive else { return }
        UIApplication.shared.isIdleTimerDisabled = true   // 屏幕不锁
        startSilenceAudio()
        registerBackgroundTasks()
        isActive = true
    }

    func stop() {
        audioPlayer?.stop(); audioPlayer = nil
        UIApplication.shared.isIdleTimerDisabled = false
        isActive = false
    }

    // 生成一段静音 WAV，循环播放 → iOS 认为 App 在播放音频，后台不冻结
    private func startSilenceAudio() {
        do {
            try AVAudioSession.sharedInstance().setCategory(.playback, mode: .default, options: [.mixWithOthers])
            try AVAudioSession.sharedInstance().setActive(true)
            let wav = makeSilenceWAV(seconds: 2)
            audioPlayer = try AVAudioPlayer(data: wav)
            audioPlayer?.numberOfLoops = -1
            audioPlayer?.volume = 0
            audioPlayer?.prepareToPlay()
            audioPlayer?.play()
        } catch {
            print("[KeepAlive] 音频启动失败: \(error)")
        }
    }

    private func makeSilenceWAV(seconds: Int) -> Data {
        let rate = 44100
        let frames = rate * seconds
        var data = Data()
        data.append(contentsOf: Array("RIFF".utf8))
        data.append(contentsOf: u32(UInt32(36 + frames * 2)))
        data.append(contentsOf: Array("WAVEfmt ".utf8))
        data.append(contentsOf: u32(16))
        data.append(contentsOf: u16(1))       // PCM
        data.append(contentsOf: u16(1))       // mono
        data.append(contentsOf: u32(UInt32(rate)))
        data.append(contentsOf: u32(UInt32(rate * 2)))
        data.append(contentsOf: u16(2))       // block align
        data.append(contentsOf: u16(16))      // bits
        data.append(contentsOf: Array("data".utf8))
        data.append(contentsOf: u32(UInt32(frames * 2)))
        data.append(contentsOf: [UInt8](repeating: 0, count: frames * 2))
        return data
    }
    private func u16(_ v: UInt16) -> [UInt8] { [UInt8(v & 0xff), UInt8(v >> 8)] }
    private func u32(_ v: UInt32) -> [UInt8] { [UInt8(v & 0xff), UInt8((v >> 8) & 0xff), UInt8((v >> 16) & 0xff), UInt8((v >> 24) & 0xff)] }

    private func registerBackgroundTasks() {
        // Info.plist 需声明 BGTaskSchedulerPermittedIdentifiers
        BGTaskScheduler.shared.register(forTaskWithIdentifier: "com.dshmobile.keepalive", using: nil) { task in
            self.handleBackground(task: task)
        }
    }
    func scheduleBackground() {
        let req = BGProcessingTaskRequest(identifier: "com.dshmobile.keepalive")
        req.requiresNetworkConnectivity = true
        req.requiresExternalPower = false
        try? BGTaskScheduler.shared.submit(req)
    }
    private func handleBackground(task: BGTask) {
        task.expirationHandler = { task.setTaskCompleted(success: false) }
        // 保活期间刷新心跳标记
        UserDefaults.standard.set(Date().timeIntervalSince1970, forKey: "dsh_beat")
        scheduleBackground()
        task.setTaskCompleted(success: true)
    }
}
