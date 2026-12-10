import Foundation
import AVFoundation

// MARK: - 单条音频曲目
struct PodcastTrack: Codable, Identifiable, Equatable {
    var id: UUID
    var title: String
    var author: String
    var urlString: String
    var durationHint: String
    var addedDate: Date

    init(id: UUID = UUID(),
         title: String,
         author: String,
         urlString: String,
         durationHint: String = "时长未知",
         addedDate: Date = Date()) {
        self.id = id
        self.title = title
        self.author = author
        self.urlString = urlString
        self.durationHint = durationHint
        self.addedDate = addedDate
    }
}

// MARK: - 播放历史条目
struct PlayHistoryItem: Codable, Identifiable, Equatable {
    var id: UUID
    var trackId: UUID
    var title: String
    var author: String
    var urlString: String
    var playedDate: Date

    init(id: UUID = UUID(),
         trackId: UUID,
         title: String,
         author: String,
         urlString: String,
         playedDate: Date = Date()) {
        self.id = id
        self.trackId = trackId
        self.title = title
        self.author = author
        self.urlString = urlString
        self.playedDate = playedDate
    }
}

// MARK: - 播客盒核心：播放、队列、历史、睡眠定时
final class PodcastCore: ObservableObject {
    // 播放器（由 View 的 @StateObject 持有本 Core，间接持有 AVPlayer）
    private let player = AVPlayer()

    @Published var queue: [PodcastTrack] = []
    @Published var history: [PlayHistoryItem] = []
    @Published var currentIndex: Int = -1
    @Published var isPlaying: Bool = false
    @Published var currentTime: Double = 0
    @Published var duration: Double = 0
    @Published var rate: Float = 1.0
    @Published var sleepRemaining: Int = 0
    @Published var errorMessage: String?

    private let queueKey = "podcastbox.queue.v1"
    private let historyKey = "podcastbox.history.v1"
    private let defaults: UserDefaults

    private var timeObserverToken: Any?
    private var itemObservation: NSKeyValueObservation?
    private var sleepTimer: Timer?

    /// 内置公开示例音频（SoundHelix 公共测试曲目）
    static let samples: [PodcastTrack] = [
        PodcastTrack(title: "示例曲目一 · 晨光", author: "SoundHelix",
                     urlString: "https://www.soundhelix.com/examples/mp3/SoundHelix-Song-1.mp3",
                     durationHint: "约 6 分钟"),
        PodcastTrack(title: "示例曲目二 · 微风", author: "SoundHelix",
                     urlString: "https://www.soundhelix.com/examples/mp3/SoundHelix-Song-2.mp3",
                     durationHint: "约 5 分钟"),
        PodcastTrack(title: "示例曲目三 · 夜航", author: "SoundHelix",
                     urlString: "https://www.soundhelix.com/examples/mp3/SoundHelix-Song-3.mp3",
                     durationHint: "约 5 分钟")
    ]

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        loadQueue()
        loadHistory()
        setupTimeObserver()
    }

    deinit {
        if let token = timeObserverToken {
            player.removeTimeObserver(token)
        }
        sleepTimer?.invalidate()
    }

    // MARK: - 时间观察
    private func setupTimeObserver() {
        let interval = CMTime(value: 1, timescale: 2)
        timeObserverToken = player.addPeriodicTimeObserver(forInterval: interval, queue: .main) { [weak self] time in
            guard let self = self else { return }
            let seconds = CMTimeGetSeconds(time)
            self.currentTime = seconds.isFinite ? seconds : 0
            // 播放到末尾自动切下一首
            if self.duration > 0, self.currentTime >= self.duration - 0.4, self.isPlaying {
                self.next()
            }
        }
    }

    // MARK: - 添加 / 删除队列
    /// 返回错误提示；成功返回 nil
    @discardableResult
    func addTrack(title: String, author: String, urlString: String) -> String? {
        let trimmedURL = urlString.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let url = URL(string: trimmedURL),
              let scheme = url.scheme?.lowercased(),
              ["http", "https"].contains(scheme),
              url.host != nil else {
            return "请输入有效的 http 或 https 音频链接。"
        }
        let t = title.trimmingCharacters(in: .whitespacesAndNewlines)
        let a = author.trimmingCharacters(in: .whitespacesAndNewlines)
        let track = PodcastTrack(title: t.isEmpty ? "未命名音频" : t,
                                 author: a.isEmpty ? "未知作者" : a,
                                 urlString: trimmedURL)
        queue.append(track)
        saveQueue()
        return nil
    }

    func addSample(_ track: PodcastTrack) {
        guard !queue.contains(where: { $0.urlString == track.urlString }) else {
            errorMessage = "该示例曲目已在队列中。"
            return
        }
        queue.append(PodcastTrack(title: track.title, author: track.author,
                                  urlString: track.urlString, durationHint: track.durationHint))
        saveQueue()
    }

    func removeQueue(at offsets: IndexSet) {
        queue.remove(atOffsets: offsets)
        saveQueue()
        if currentIndex >= queue.count {
            stopPlayback()
        }
    }

    func deleteTrack(_ track: PodcastTrack) {
        guard let index = queue.firstIndex(where: { $0.id == track.id }) else { return }
        removeQueue(at: IndexSet(integer: index))
    }

    func clearQueue() {
        stopPlayback()
        queue.removeAll()
        saveQueue()
    }

    // MARK: - 播放控制
    func play(track: PodcastTrack) {
        guard let index = queue.firstIndex(where: { $0.id == track.id }) else { return }
        play(at: index)
    }

    func play(at index: Int) {
        guard queue.indices.contains(index) else { return }
        currentIndex = index
        let track = queue[index]
        recordHistory(track)

        let trimmed = track.urlString.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let url = URL(string: trimmed),
              let scheme = url.scheme?.lowercased(),
              ["http", "https"].contains(scheme), url.host != nil else {
            errorMessage = "链接无效，请检查该曲目的音频地址。"
            return
        }

        itemObservation = nil
        let item = AVPlayerItem(url: url)
        itemObservation = item.observe(\.status, options: [.initial, .new]) { [weak self] observedItem, _ in
            guard let self = self else { return }
            DispatchQueue.main.async {
                switch observedItem.status {
                case .readyToPlay:
                    let seconds = CMTimeGetSeconds(observedItem.duration)
                    self.duration = (seconds.isFinite && seconds > 0) ? seconds : 0
                    self.errorMessage = nil
                case .failed:
                    self.isPlaying = false
                    self.errorMessage = "音频加载失败，请检查网络或链接后重试。"
                case .unknown:
                    break
                @unknown default:
                    break
                }
            }
        }

        player.replaceCurrentItem(with: item)
        currentTime = 0
        duration = 0
        player.playImmediately(atRate: rate)
        isPlaying = true
    }

    func togglePlayPause() {
        if currentIndex < 0 {
            if !queue.isEmpty { play(at: 0) }
            return
        }
        if isPlaying {
            player.pause()
            isPlaying = false
        } else {
            player.playImmediately(atRate: rate)
            isPlaying = true
        }
    }

    func next() {
        let target = currentIndex + 1
        if queue.indices.contains(target) {
            play(at: target)
        } else {
            player.pause()
            isPlaying = false
        }
    }

    func previous() {
        if currentTime > 3 {
            seek(to: 0)
            return
        }
        let target = currentIndex - 1
        if queue.indices.contains(target) {
            play(at: target)
        } else if currentIndex >= 0 {
            seek(to: 0)
        }
    }

    func seek(to seconds: Double) {
        guard duration > 0 else { return }
        let clamped = min(max(seconds, 0), duration)
        let time = CMTimeMakeWithSeconds(clamped, preferredTimescale: 600)
        player.seek(to: time)
        currentTime = clamped
    }

    func setRate(_ newRate: Float) {
        rate = newRate
        if isPlaying { player.rate = newRate }
    }

    private func stopPlayback() {
        player.pause()
        isPlaying = false
        currentIndex = -1
        currentTime = 0
        duration = 0
        itemObservation = nil
        player.replaceCurrentItem(with: nil)
    }

    // MARK: - 睡眠定时
    func startSleepTimer(minutes: Int) {
        cancelSleepTimer()
        sleepRemaining = minutes * 60
        guard sleepRemaining > 0 else { return }
        sleepTimer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
            guard let self = self else { return }
            self.sleepRemaining -= 1
            if self.sleepRemaining <= 0 {
                self.sleepRemaining = 0
                self.player.pause()
                self.isPlaying = false
                self.sleepTimer?.invalidate()
                self.sleepTimer = nil
            }
        }
    }

    func cancelSleepTimer() {
        sleepTimer?.invalidate()
        sleepTimer = nil
        sleepRemaining = 0
    }

    // MARK: - 播放历史
    func clearHistory() {
        history.removeAll()
        saveHistory()
    }

    func removeHistory(at offsets: IndexSet) {
        history.remove(atOffsets: offsets)
        saveHistory()
    }

    private func recordHistory(_ track: PodcastTrack) {
        let item = PlayHistoryItem(trackId: track.id, title: track.title,
                                   author: track.author, urlString: track.urlString)
        history.removeAll { $0.trackId == track.id }
        history.insert(item, at: 0)
        if history.count > 30 { history = Array(history.prefix(30)) }
        saveHistory()
    }

    // MARK: - 持久化
    private func saveQueue() {
        guard let data = try? JSONEncoder().encode(queue) else { return }
        defaults.set(data, forKey: queueKey)
    }

    private func loadQueue() {
        guard let data = defaults.data(forKey: queueKey),
              let decoded = try? JSONDecoder().decode([PodcastTrack].self, from: data) else { return }
        queue = decoded
    }

    private func saveHistory() {
        guard let data = try? JSONEncoder().encode(history) else { return }
        defaults.set(data, forKey: historyKey)
    }

    private func loadHistory() {
        guard let data = defaults.data(forKey: historyKey),
              let decoded = try? JSONDecoder().decode([PlayHistoryItem].self, from: data) else { return }
        history = decoded
    }
}
