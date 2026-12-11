import SwiftUI
import UIKit

struct PlaylistMakerView: View {
    @StateObject private var store = PlaylistMakerStore()
    @State private var tab = 0
    @State private var showNewPlaylist = false
    @State private var showAddTrack = false
    @State private var showLibrary = false
    @State private var showSmart = false
    @State private var showIO = false
    @State private var showAlert = false
    @State private var alertMessage = ""
    @State private var newPlaylistName = ""
    @State private var newPlaylistDesc = ""
    @State private var newPlaylistTags = ""
    @State private var newPlaylistColor = 0x6FA8DC
    @State private var trackTitle = ""
    @State private var trackArtist = ""
    @State private var trackAlbum = ""
    @State private var trackDuration = "180"
    @State private var trackGenre = "流行"
    @State private var libraryQuery = ""
    @State private var smartName = "智能歌单"
    @State private var smartKeyword = ""
    @State private var smartGenre = ""
    @State private var smartMin = "0"
    @State private var smartMax = "3600"
    @State private var smartFromLibrary = true
    @State private var exportText = ""
    @State private var importText = ""

    private let tabs = ["歌单", "曲目", "队列", "统计"]
    private let colorChoices = [0x6FA8DC, 0x3C3C6E, 0xE0A458, 0x57A773, 0xC1694F, 0x8E7CC3]

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                Picker("模块", selection: $tab) {
                    ForEach(0..<tabs.count, id: \.self) { i in Text(tabs[i]).tag(i) }
                }
                .pickerStyle(.segmented).padding(.horizontal)
                Group {
                    switch tab {
                    case 0: playlistTab
                    case 1: tracksTab
                    case 2: queueTab
                    default: statsTab
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            .navigationTitle("歌单工坊").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Menu {
                        Button { showIO = true } label: { Label("导入/导出", systemImage: "externaldrive") }
                        Button { tab = 3 } label: { Label("统计", systemImage: "chart.bar") }
                    } label: { Image(systemName: "ellipsis.circle") }
                }
            }
            .sheet(isPresented: $showNewPlaylist) { newPlaylistSheet }
            .sheet(isPresented: $showAddTrack) { addTrackSheet }
            .sheet(isPresented: $showLibrary) { librarySheet }
            .sheet(isPresented: $showSmart) { smartSheet }
            .sheet(isPresented: $showIO) { ioSheet }
            .alert("提示", isPresented: $showAlert) {
                Button("确定", role: .cancel) {}
            } message: { Text(alertMessage) }
        }
    }

    private var playlistTab: some View {
        List {
            Section("我的歌单（\(store.playlists.count)）") {
                ForEach(store.playlists) { list in
                    HStack(spacing: 12) {
                        RoundedRectangle(cornerRadius: 10).fill(playlistMakerColor(list.coverHex))
                            .frame(width: 46, height: 46)
                            .overlay(Image(systemName: "music.note").foregroundStyle(.white))
                        VStack(alignment: .leading, spacing: 4) {
                            Text(list.name).font(.headline)
                            Text("\(list.tracks.count) 首 · \(list.tags.isEmpty ? "无标签" : list.tags.joined(separator: " / "))")
                                .font(.caption).foregroundStyle(.secondary)
                        }
                        Spacer()
                        if store.selectedPlaylistID == list.id {
                            Image(systemName: "checkmark.circle.fill").foregroundStyle(.blue)
                        }
                    }
                    .contentShape(Rectangle())
                    .onTapGesture { store.selectedPlaylistID = list.id }
                }
                .onDelete { offsets in
                    for i in offsets.sorted().reversed() {
                        if store.playlists.indices.contains(i) { store.deletePlaylist(id: store.playlists[i].id) }
                    }
                }
            }
            Section {
                Button { showNewPlaylist = true } label: { Label("新建歌单", systemImage: "plus.circle.fill") }
                Button { showSmart = true } label: { Label("智能歌单生成", systemImage: "wand.and.stars") }
            }
        }
    }

    private var tracksTab: some View {
        VStack(spacing: 8) {
            if let list = store.selectedPlaylist {
                HStack {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(list.name).font(.title3.bold())
                        Text(list.playlistDescription).font(.caption).foregroundStyle(.secondary)
                    }
                    Spacer()
                    Button("生成队列") { store.generateQueue(from: list.id); tab = 2 }
                        .buttonStyle(.borderedProminent)
                }.padding(.horizontal)
                List {
                    ForEach(list.tracks.indices, id: \.self) { index in
                        let track = list.tracks[index]
                        HStack(spacing: 8) {
                            Text("\(index + 1)").foregroundStyle(.secondary).frame(width: 20)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(track.title).font(.subheadline.bold())
                                Text("\(track.artist) · \(track.album) · \(track.genre) · \(playlistMakerDurationText(track.duration))")
                                    .font(.caption).foregroundStyle(.secondary)
                            }
                            Spacer()
                            Button { store.moveTrackByStep(in: list.id, id: track.id, step: -1) } label: {
                                Image(systemName: "chevron.up")
                            }.buttonStyle(.borderless)
                            Button { store.moveTrackByStep(in: list.id, id: track.id, step: 1) } label: {
                                Image(systemName: "chevron.down")
                            }.buttonStyle(.borderless)
                        }
                    }
                    .onMove { offsets, dest in store.moveTrack(in: list.id, from: offsets, to: dest) }
                    .onDelete { offsets in
                        for i in offsets.sorted().reversed() {
                            if list.tracks.indices.contains(i) { store.deleteTrack(id: list.tracks[i].id, in: list.id) }
                        }
                    }
                }
                HStack {
                    Button { showAddTrack = true } label: { Label("手动添加", systemImage: "plus") }
                    Button { showLibrary = true } label: { Label("曲库导入", systemImage: "music.note.list") }
                }.buttonStyle(.bordered).padding(.horizontal)
            } else {
                ContentUnavailableView("还没有歌单", systemImage: "music.note.list",
                                       description: Text("请先到“歌单”页新建一个。"))
            }
        }
    }

    private var queueTab: some View {
        VStack(spacing: 12) {
            VStack(spacing: 6) {
                Text("正在播放").font(.caption).foregroundStyle(.secondary)
                if let now = store.nowPlayingTrack {
                    Text(now.title).font(.title2.bold())
                    Text("\(now.artist) · \(now.album)").font(.subheadline).foregroundStyle(.secondary)
                } else {
                    Text("暂无曲目").font(.title3).foregroundStyle(.secondary)
                }
            }
            .frame(maxWidth: .infinity).padding()
            .background(RoundedRectangle(cornerRadius: 14).fill(Color(.secondarySystemBackground)))
            .padding(.horizontal)
            Picker("播放模式", selection: Binding(get: { store.playMode },
                                                   set: { store.setPlayMode($0) })) {
                ForEach(PlaylistMakerPlayMode.allCases) { mode in Text(mode.label).tag(mode) }
            }.pickerStyle(.segmented).padding(.horizontal)
            HStack(spacing: 48) {
                Button { store.previousTrack() } label: { Image(systemName: "backward.fill").font(.title) }
                Button { store.nextTrack() } label: { Image(systemName: "forward.fill").font(.title) }
            }.buttonStyle(.borderless)
            Text("队列 \(store.queue.count) 首 · 第 \(store.queueIndex + 1) 首")
                .font(.caption).foregroundStyle(.secondary)
            List {
                ForEach(store.queue.indices, id: \.self) { index in
                    let track = store.queue[index]
                    HStack {
                        Image(systemName: track.id == store.nowPlayingID ? "speaker.wave.2.fill" : "music.note")
                            .foregroundStyle(track.id == store.nowPlayingID ? Color.blue : Color.secondary)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(track.title)
                            Text("\(track.artist) · \(playlistMakerDurationText(track.duration))")
                                .font(.caption).foregroundStyle(.secondary)
                        }
                    }
                }
            }
            Text(store.statusMessage).font(.footnote).foregroundStyle(.secondary).padding(.horizontal)
        }
    }

    private var statsTab: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 12) {
                    statCard("歌单数", "\(store.playlists.count)")
                    statCard("总曲目", "\(store.totalTrackCount)")
                    statCard("总时长", playlistMakerDurationText(store.totalDuration))
                    statCard("播放模式", store.playMode.label)
                }
                VStack(alignment: .leading, spacing: 8) {
                    Text("风格分布").font(.headline)
                    genreChart
                }
                HStack {
                    Button("导出 JSON") { showIO = true }
                    Button("智能生成") { showSmart = true }
                }.buttonStyle(.bordered)
            }.padding()
        }
    }

    private func statCard(_ title: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title).font(.caption).foregroundStyle(.secondary)
            Text(value).font(.title3.bold())
        }
        .frame(maxWidth: .infinity, alignment: .leading).padding()
        .background(RoundedRectangle(cornerRadius: 12).fill(Color(.secondarySystemBackground)))
    }

    private var genreChart: some View {
        let items = store.genreDistribution
        let peak = items.map { $0.count }.max() ?? 1
        return Group {
            if items.isEmpty {
                Text("暂无数据").font(.caption).foregroundStyle(.secondary)
            } else {
                HStack(alignment: .bottom, spacing: 14) {
                    ForEach(items) { item in
                        VStack(spacing: 4) {
                            Text("\(item.count)").font(.caption2).foregroundStyle(.secondary)
                            GeometryReader { geo in
                                VStack {
                                    Spacer(minLength: 0)
                                    RoundedRectangle(cornerRadius: 4).fill(Color.accentColor)
                                        .frame(height: geo.size.height * CGFloat(item.count) / CGFloat(max(peak, 1)))
                                }
                            }.frame(width: 28, height: 80)
                            Text(item.genre).font(.caption2).lineLimit(1)
                        }
                    }
                }.frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }

    private var newPlaylistSheet: some View {
        NavigationStack {
            Form {
                Section("基本信息") {
                    TextField("歌单名称", text: $newPlaylistName)
                    TextField("描述", text: $newPlaylistDesc)
                    TextField("标签（逗号分隔）", text: $newPlaylistTags)
                }
                Section("封面色") {
                    HStack(spacing: 10) {
                        ForEach(colorChoices, id: \.self) { hex in
                            Button { newPlaylistColor = hex } label: {
                                Circle().fill(playlistMakerColor(hex)).frame(width: 30, height: 30)
                                    .overlay(Circle().stroke(newPlaylistColor == hex ? Color.primary : Color.clear,
                                                             lineWidth: 2))
                            }.buttonStyle(.borderless)
                        }
                    }
                }
            }
            .navigationTitle("新建歌单").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("取消") { showNewPlaylist = false } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("保存") {
                        store.addPlaylist(name: newPlaylistName, description: newPlaylistDesc,
                                          hex: newPlaylistColor, tags: newTagsArray())
                        newPlaylistName = ""
                        newPlaylistDesc = ""
                        newPlaylistTags = ""
                        showNewPlaylist = false
                    }
                }
            }
        }
    }

    private var addTrackSheet: some View {
        NavigationStack {
            Form {
                Section("曲目信息") {
                    TextField("标题", text: $trackTitle)
                    TextField("歌手", text: $trackArtist)
                    TextField("专辑", text: $trackAlbum)
                    TextField("时长（秒）", text: $trackDuration).keyboardType(.numberPad)
                    TextField("风格", text: $trackGenre)
                }
            }
            .navigationTitle("添加曲目").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("取消") { showAddTrack = false } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("添加") {
                        guard let list = store.selectedPlaylist else { return }
                        store.addManualTrack(title: trackTitle, artist: trackArtist, album: trackAlbum,
                                             duration: Double(trackDuration) ?? 180,
                                             genre: trackGenre, to: list.id)
                        trackTitle = ""
                        trackArtist = ""
                        trackAlbum = ""
                        trackGenre = ""
                        showAddTrack = false
                    }
                }
            }
        }
    }

    private var librarySheet: some View {
        NavigationStack {
            VStack(spacing: 10) {
                if store.useDemoMode {
                    HStack(spacing: 8) {
                        Image(systemName: "info.circle.fill")
                        Text("演示模式：使用内置示例曲目（音乐库未授权或 SDK 不支持 MediaPlayer）")
                            .font(.footnote)
                    }
                    .padding().background(Color.orange.opacity(0.12)).cornerRadius(10).padding(.horizontal)
                }
                #if canImport(MediaPlayer)
                if !store.useDemoMode {
                    Button("重新请求音乐库授权") { store.requestLibraryAccess() }.buttonStyle(.bordered)
                }
                #endif
                TextField("搜索标题 / 歌手 / 专辑", text: $libraryQuery)
                    .textFieldStyle(.roundedBorder).padding(.horizontal)
                List {
                    ForEach(store.searchLibrary(libraryQuery)) { track in
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(track.title)
                                Text("\(track.artist) · \(track.album) · \(playlistMakerDurationText(track.duration))")
                                    .font(.caption).foregroundStyle(.secondary)
                            }
                            Spacer()
                            Button("加入") {
                                guard let list = store.selectedPlaylist else { return }
                                store.addTrack(track, to: list.id)
                            }.buttonStyle(.borderedProminent)
                        }
                    }
                }
            }
            .navigationTitle(store.useDemoMode ? "示例曲目库" : "本机音乐库")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("完成") { showLibrary = false } }
            }
        }
    }

    private var smartSheet: some View {
        NavigationStack {
            Form {
                Section("规则") {
                    TextField("歌单名称", text: $smartName)
                    TextField("关键词（标题/歌手/专辑）", text: $smartKeyword)
                    TextField("风格包含", text: $smartGenre)
                    TextField("最短时长（秒）", text: $smartMin).keyboardType(.numberPad)
                    TextField("最长时长（秒）", text: $smartMax).keyboardType(.numberPad)
                }
                Section("来源") {
                    Picker("曲目范围", selection: $smartFromLibrary) {
                        Text("全部曲库").tag(true)
                        Text("当前歌单").tag(false)
                    }.pickerStyle(.segmented)
                }
            }
            .navigationTitle("智能歌单").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("取消") { showSmart = false } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("生成") {
                        let rule = PlaylistMakerSmartRule(keyword: smartKeyword, genre: smartGenre,
                                                          minDuration: Double(smartMin) ?? 0,
                                                          maxDuration: Double(smartMax) ?? 3600)
                        store.makeSmartPlaylist(name: smartName, rule: rule,
                                                sourceID: smartFromLibrary ? nil : store.selectedPlaylistID)
                        showSmart = false
                        tab = 0
                    }
                }
            }
        }
    }

    private var ioSheet: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    Text("导出：生成 JSON 备份文本").font(.headline)
                    TextEditor(text: $exportText).frame(height: 120)
                        .overlay(RoundedRectangle(cornerRadius: 6).stroke(Color.secondary.opacity(0.3)))
                    Button("生成导出文本") {
                        guard let data = try? store.exportJSON(),
                              let text = String(data: data, encoding: .utf8) else { return }
                        exportText = text
                    }.buttonStyle(.bordered)
                    Divider()
                    Text("导入：粘贴 JSON 后覆盖本地数据").font(.headline)
                    TextEditor(text: $importText).frame(height: 120)
                        .overlay(RoundedRectangle(cornerRadius: 6).stroke(Color.secondary.opacity(0.3)))
                    Button("导入并覆盖") {
                        guard let data = importText.data(using: .utf8) else { return }
                        do {
                            try store.importJSON(data)
                            alertMessage = "导入成功"
                        } catch {
                            alertMessage = "导入失败：\(error.localizedDescription)"
                        }
                        showAlert = true
                        showIO = false
                    }.buttonStyle(.borderedProminent)
                }.padding()
            }
            .navigationTitle("导入 / 导出").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("完成") { showIO = false } }
            }
        }
    }

    private func newTagsArray() -> [String] {
        newPlaylistTags.split(separator: ",")
            .map { String($0).trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
    }
}

@MainActor
#Preview {
    PlaylistMakerView()
}
