import Foundation
import SwiftUI
#if canImport(MediaPlayer)
import MediaPlayer
#endif
// MARK: - 模型
struct PlaylistMakerTrack: Identifiable, Codable, Hashable {
    var id: UUID = UUID()
    var title: String
    var artist: String
    var album: String
    var duration: TimeInterval
    var genre: String
}
struct PlaylistMakerPlaylist: Identifiable, Codable, Hashable {
    var id: UUID = UUID()
    var name: String
    var playlistDescription: String
    var coverHex: Int
    var tags: [String]
    var tracks: [PlaylistMakerTrack]
}
struct PlaylistMakerSnapshot: Codable {
    var playlists: [PlaylistMakerPlaylist]
    var playModeRaw: Int
}

struct PlaylistMakerGenreStat: Identifiable {
    var id: String { genre }
    var genre: String
    var count: Int
}
func playlistMakerColor(_ hex: Int) -> Color {
    let r = Double((hex >> 16) & 0xFF) / 255.0
    let g = Double((hex >> 8) & 0xFF) / 255.0
    let b = Double(hex & 0xFF) / 255.0
    return Color(red: r, green: g, blue: b)
}
func playlistMakerDurationText(_ seconds: TimeInterval) -> String {
    let total = max(0, Int(seconds))
    return String(format: "%d:%02d", total / 60, total % 60)
}
enum PlaylistMakerPlayMode: Int, Codable, CaseIterable, Identifiable {
    case sequential = 0, shuffle = 1, singleLoop = 2
    var id: Int { rawValue }
    var label: String {
        switch self {
        case .sequential: return "顺序播放"
        case .shuffle: return "随机播放"
        case .singleLoop: return "单曲循环"
        }
    }
}
struct PlaylistMakerSmartRule {
    var keyword: String = ""
    var genre: String = ""
    var minDuration: TimeInterval = 0
    var maxDuration: TimeInterval = 3600
    func matches(_ track: PlaylistMakerTrack) -> Bool {
        let key = keyword.trimmingCharacters(in: .whitespacesAndNewlines)
        if !key.isEmpty {
            let hit = track.title.localizedCaseInsensitiveContains(key)
                || track.artist.localizedCaseInsensitiveContains(key)
                || track.album.localizedCaseInsensitiveContains(key)
            if !hit { return false }
        }
        let g = genre.trimmingCharacters(in: .whitespacesAndNewlines)
        if !g.isEmpty && !track.genre.localizedCaseInsensitiveContains(g) { return false }
        return track.duration >= minDuration && track.duration <= maxDuration
    }
}
// MARK: - Store
@MainActor
final class PlaylistMakerStore: ObservableObject {
    @Published var playlists: [PlaylistMakerPlaylist]
    @Published var selectedPlaylistID: UUID?
    @Published var queue: [PlaylistMakerTrack] = []
    @Published var queueIndex: Int = 0
    @Published var playMode: PlaylistMakerPlayMode = .sequential
    @Published var nowPlayingID: UUID?
    @Published var libraryTracks: [PlaylistMakerTrack] = []
    @Published var useDemoMode: Bool = false
    @Published var statusMessage: String = ""
    init() {
        let snapshot = PlaylistMakerStore.loadSnapshot()
        self.playlists = snapshot.playlists
        self.playMode = PlaylistMakerPlayMode(rawValue: snapshot.playModeRaw) ?? .sequential
        self.selectedPlaylistID = snapshot.playlists.first?.id
        self.libraryTracks = PlaylistMakerStore.demoLibraryTracks
        #if canImport(MediaPlayer)
        if MPMediaLibrary.authorizationStatus() == .authorized {
            self.useDemoMode = false
            self.loadLocalLibrary()
            self.statusMessage = "已连接本机音乐库。"
        } else {
            self.useDemoMode = true
            self.statusMessage = "未获得音乐库权限，已切换到内置演示曲目。"
        }
        #else
        self.useDemoMode = true
        self.statusMessage = "当前 SDK 不支持 MediaPlayer，已使用内置演示曲目。"
        #endif
    }
    var selectedPlaylist: PlaylistMakerPlaylist? {
        playlists.first { $0.id == selectedPlaylistID }
    }
    var nowPlayingTrack: PlaylistMakerTrack? {
        queue.first { $0.id == nowPlayingID }
    }
    var totalTrackCount: Int {
        playlists.reduce(0) { $0 + $1.tracks.count }
    }
    var totalDuration: TimeInterval {
        playlists.reduce(0) { sum, list in sum + list.tracks.reduce(0) { $0 + $1.duration } }
    }
    var genreDistribution: [PlaylistMakerGenreStat] {
        var counts: [String: Int] = [:]
        for list in playlists {
            for track in list.tracks { counts[track.genre, default: 0] += 1 }
        }
        return counts.map { PlaylistMakerGenreStat(genre: $0.key, count: $0.value) }
            .sorted { $0.count > $1.count }
    }
    // MARK: 歌单 CRUD
    func addPlaylist(name: String, description: String, hex: Int, tags: [String]) {
        let clean = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty else { return }
        let list = PlaylistMakerPlaylist(name: clean, playlistDescription: description,
                                         coverHex: hex, tags: tags, tracks: [])
        playlists.append(list)
        selectedPlaylistID = list.id
        persist()
    }
    func deletePlaylist(id: UUID) {
        guard let index = playlists.firstIndex(where: { $0.id == id }) else { return }
        playlists.remove(at: index)
        if selectedPlaylistID == id { selectedPlaylistID = playlists.first?.id }
        persist()
    }
    // MARK: 曲目管理
    func addTrack(_ track: PlaylistMakerTrack, to playlistID: UUID) {
        guard let index = playlists.firstIndex(where: { $0.id == playlistID }) else { return }
        playlists[index].tracks.append(track)
        persist()
    }
    func addManualTrack(title: String, artist: String, album: String,
                        duration: TimeInterval, genre: String, to playlistID: UUID) {
        let t = PlaylistMakerTrack(title: title.trimmingCharacters(in: .whitespacesAndNewlines),
                                   artist: artist.trimmingCharacters(in: .whitespacesAndNewlines),
                                   album: album.trimmingCharacters(in: .whitespacesAndNewlines),
                                   duration: duration,
                                   genre: genre.trimmingCharacters(in: .whitespacesAndNewlines))
        guard !t.title.isEmpty else { return }
        addTrack(t, to: playlistID)
    }
    func deleteTrack(id: UUID, in playlistID: UUID) {
        guard let index = playlists.firstIndex(where: { $0.id == playlistID }) else { return }
        playlists[index].tracks.removeAll { $0.id == id }
        persist()
    }
    func moveTrack(in playlistID: UUID, from offsets: IndexSet, to destination: Int) {
        guard let index = playlists.firstIndex(where: { $0.id == playlistID }) else { return }
        playlists[index].tracks.move(fromOffsets: offsets, toOffset: destination)
        persist()
    }
    func moveTrackByStep(in playlistID: UUID, id: UUID, step: Int) {
        guard let index = playlists.firstIndex(where: { $0.id == playlistID }) else { return }
        let tracks = playlists[index].tracks
        guard let from = tracks.firstIndex(where: { $0.id == id }) else { return }
        let to = from + step
        guard to >= 0, to < tracks.count else { return }
        playlists[index].tracks.move(fromOffsets: IndexSet(integer: from),
                                     toOffset: to > from ? to + 1 : to)
        persist()
    }
    // MARK: 播放队列
    func generateQueue(from playlistID: UUID) {
        guard let list = playlists.first(where: { $0.id == playlistID }) else { return }
        var items = list.tracks
        if playMode == .shuffle { items.shuffle() }
        queue = items
        queueIndex = 0
        nowPlayingID = items.first?.id
        statusMessage = "已从「\(list.name)」生成队列，共 \(items.count) 首。"
    }
    func setPlayMode(_ mode: PlaylistMakerPlayMode) {
        playMode = mode
        persist()
    }
    func nextTrack() {
        guard !queue.isEmpty else { return }
        switch playMode {
        case .singleLoop: break
        case .shuffle:
            var i = Int.random(in: 0..<queue.count)
            if queue.count > 1 && i == queueIndex { i = (i + 1) % queue.count }
            queueIndex = i
        case .sequential:
            queueIndex = (queueIndex + 1) % queue.count
        }
        nowPlayingID = queue[queueIndex].id
    }
    func previousTrack() {
        guard !queue.isEmpty else { return }
        if playMode == .shuffle {
            queueIndex = Int.random(in: 0..<queue.count)
        } else {
            queueIndex = (queueIndex - 1 + queue.count) % queue.count
        }
        nowPlayingID = queue[queueIndex].id
    }
    // MARK: 智能歌单
    func makeSmartPlaylist(name: String, rule: PlaylistMakerSmartRule, sourceID: UUID?) {
        let source: [PlaylistMakerTrack]
        if let sid = sourceID, let list = playlists.first(where: { $0.id == sid }) {
            source = list.tracks
        } else {
            source = libraryTracks
        }
        let clean = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let list = PlaylistMakerPlaylist(name: clean.isEmpty ? "智能歌单" : clean,
                                         playlistDescription: "本地规则筛选生成",
                                         coverHex: 0x57A773, tags: ["智能"],
                                         tracks: source.filter { rule.matches($0) })
        playlists.append(list)
        selectedPlaylistID = list.id
        persist()
    }
    // MARK: MediaPlayer 接入
    #if canImport(MediaPlayer)
    func requestLibraryAccess() {
        MPMediaLibrary.requestAuthorization { status in
            Task { @MainActor [weak self] in
                guard let self = self else { return }
                if status == .authorized {
                    self.useDemoMode = false
                    self.loadLocalLibrary()
                    self.statusMessage = "音乐库已授权，共 \(self.libraryTracks.count) 首。"
                } else {
                    self.useDemoMode = true
                    self.statusMessage = "权限被拒绝，继续使用内置演示曲目。"
                }
            }
        }
    }
    private func loadLocalLibrary() {
        guard let items = MPMediaQuery.songs().items else {
            libraryTracks = []
            return
        }
        var result: [PlaylistMakerTrack] = []
        for item in items {
            let track = PlaylistMakerTrack(title: item.title ?? "未知标题",
                                           artist: item.artist ?? "未知歌手",
                                           album: item.albumTitle ?? "未知专辑",
                                           duration: item.playbackDuration,
                                           genre: item.genre ?? "未分类")
            result.append(track)
        }
        libraryTracks = result
    }
    #endif
    func searchLibrary(_ text: String) -> [PlaylistMakerTrack] {
        let key = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !key.isEmpty else { return libraryTracks }
        return libraryTracks.filter {
            $0.title.localizedCaseInsensitiveContains(key)
                || $0.artist.localizedCaseInsensitiveContains(key)
                || $0.album.localizedCaseInsensitiveContains(key)
        }
    }
    // MARK: 持久化 / 导入导出
    private static func fileURL() -> URL {
        let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        return docs.appendingPathComponent("playlistmaker_snapshot.json")
    }
    private func makeSnapshot() -> PlaylistMakerSnapshot {
        PlaylistMakerSnapshot(playlists: playlists, playModeRaw: playMode.rawValue)
    }
    private static func loadSnapshot() -> PlaylistMakerSnapshot {
        guard let data = try? Data(contentsOf: fileURL()),
              let decoded = try? JSONDecoder().decode(PlaylistMakerSnapshot.self, from: data),
              !decoded.playlists.isEmpty else {
            return PlaylistMakerSnapshot(playlists: samplePlaylists, playModeRaw: 0)
        }
        return decoded
    }
    func persist() {
        guard let data = try? JSONEncoder().encode(makeSnapshot()) else { return }
        try? data.write(to: PlaylistMakerStore.fileURL(), options: .atomic)
    }
    func exportJSON() throws -> Data {
        try JSONEncoder().encode(makeSnapshot())
    }
    func importJSON(_ data: Data) throws {
        let decoded = try JSONDecoder().decode(PlaylistMakerSnapshot.self, from: data)
        playlists = decoded.playlists
        playMode = PlaylistMakerPlayMode(rawValue: decoded.playModeRaw) ?? .sequential
        selectedPlaylistID = playlists.first?.id
        queue = []
        nowPlayingID = nil
        persist()
    }
    // MARK: 示例数据
    static var demoLibraryTracks: [PlaylistMakerTrack] {
        [
            PlaylistMakerTrack(title: "晨光", artist: "林间", album: "清晨", duration: 212, genre: "轻音乐"),
            PlaylistMakerTrack(title: "雨落窗台", artist: "周然", album: "慢时光", duration: 245, genre: "爵士"),
            PlaylistMakerTrack(title: "霓虹公路", artist: "Echo", album: "Night Drive", duration: 198, genre: "电子"),
            PlaylistMakerTrack(title: "远行", artist: "陈默", album: "路上", duration: 276, genre: "民谣"),
            PlaylistMakerTrack(title: "蓝色节拍", artist: "Neon", album: "Pulse", duration: 184, genre: "电子"),
            PlaylistMakerTrack(title: "午夜咖啡", artist: "周然", album: "慢时光", duration: 230, genre: "爵士"),
            PlaylistMakerTrack(title: "山谷回响", artist: "林间", album: "清晨", duration: 263, genre: "轻音乐"),
            PlaylistMakerTrack(title: "旧唱片", artist: "陈默", album: "路上", duration: 201, genre: "民谣")
        ]
    }
    static var samplePlaylists: [PlaylistMakerPlaylist] {
        let d = demoLibraryTracks
        return [
            PlaylistMakerPlaylist(name: "晨间专注", playlistDescription: "适合清晨工作的轻音乐",
                                  coverHex: 0x6FA8DC, tags: ["专注", "轻音乐"], tracks: [d[0], d[6]]),
            PlaylistMakerPlaylist(name: "深夜驾驶", playlistDescription: "夜路上的电子节拍",
                                  coverHex: 0x3C3C6E, tags: ["电子", "驾驶"], tracks: [d[2], d[4]]),
            PlaylistMakerPlaylist(name: "周末放松", playlistDescription: "一杯咖啡的爵士午后",
                                  coverHex: 0xE0A458, tags: ["放松", "爵士"], tracks: [d[1], d[5], d[3]])
        ]
    }
}
