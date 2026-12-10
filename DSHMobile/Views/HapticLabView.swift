import SwiftUI
import UIKit
import UniformTypeIdentifiers

// 主视图：无参构造，可直接 .sheet { HapticLabView() }
struct HapticLabView: View {
    @StateObject private var core = HapticLabCore()
    @State private var draft: [HapticEvent] = []
    @State private var selectedID: UUID?
    @State private var patternName: String = ""
    @State private var exportText: String = ""
    @State private var showExport: Bool = false
    @State private var showFileExporter: Bool = false
    private let tints: [Color] = [.pink, .green, .orange, .blue, .purple]

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 20) {
                    headerCard
                    presetsSection
                    timelineSection
                    editorSection
                    saveSection
                    customSection
                }.padding()
            }.background(Color(.systemGroupedBackground))
            .navigationTitle("触感编排实验室")
            .navigationBarTitleDisplayMode(.inline)
            .sheet(isPresented: $showExport) { jsonSheet }
            .fileExporter(isPresented: $showFileExporter,
                          document: HapticJSONDocument(text: exportText),
                          contentType: .json, defaultFilename: "触感模式") { result in
                if case .success = result { core.statusMessage = "JSON 文件已导出" }
            }
        }
    }

    private var headerCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                Image(systemName: "waveform.path.ecg").font(.title2.weight(.semibold))
                Text("用节奏与力度，编排属于你的震动语言").font(.subheadline.weight(.medium))
            }.foregroundStyle(.white)
            HStack(spacing: 8) {
                Circle().fill(core.isPlaying ? Color.green : Color.white.opacity(0.7))
                    .frame(width: 8, height: 8)
                Text(core.statusMessage).font(.caption).foregroundStyle(.white.opacity(0.9))
                Spacer()
            }
            Button { core.play(events: draft) } label: {
                Label(core.isPlaying ? "播放中…" : "试听当前编排",
                      systemImage: core.isPlaying ? "waveform" : "play.fill")
                    .font(.subheadline.weight(.semibold))
                    .frame(maxWidth: .infinity).padding(.vertical, 10)
                    .background(.white.opacity(0.2), in: Capsule())
            }.buttonStyle(.plain).foregroundStyle(.white).disabled(draft.isEmpty)
        }.padding(16)
        .background(LinearGradient(colors: [.indigo, .purple, .pink.opacity(0.8)],
                                   startPoint: .topLeading, endPoint: .bottomTrailing))
        .clipShape(RoundedRectangle(cornerRadius: 20))
        .shadow(color: .purple.opacity(0.2), radius: 10, y: 4)
        .animation(.spring(response: 0.35), value: core.isPlaying)
    }

    private var presetsSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            sectionTitle("预设触感", icon: "sparkles")
            LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 12) {
                ForEach(core.presets.indices, id: \.self) { index in
                    presetCard(core.presets[index], tint: tints[index % tints.count])
                }
            }
        }
    }

    @ViewBuilder
    private func presetCard(_ mode: HapticMode, tint: Color) -> some View {
        Button {
            core.play(mode: mode)
            draft = mode.events
            selectedID = draft.first?.id
        } label: {
            VStack(alignment: .leading, spacing: 8) {
                Image(systemName: icon(for: mode.name)).font(.title2)
                Text(mode.name).font(.headline)
                Text("\(mode.events.count) 个事件 · \(Int(mode.duration)) 秒")
                    .font(.caption2).opacity(0.85)
            }.frame(maxWidth: .infinity, alignment: .leading).padding(14)
            .foregroundStyle(.white)
            .background(LinearGradient(colors: [tint, tint.opacity(0.6)],
                                       startPoint: .topLeading, endPoint: .bottomTrailing))
            .clipShape(RoundedRectangle(cornerRadius: 16))
        }.buttonStyle(.plain)
    }

    private func icon(for name: String) -> String {
        ["心跳": "heart.fill", "成功": "checkmark.circle.fill", "警告": "exclamationmark.triangle.fill",
         "雨滴": "drop.fill", "打字机": "keyboard"][name] ?? "waveform"
    }

    private var timelineSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            sectionTitle("时间轴预览", icon: "clock")
            HStack {
                Text("总时长")
                Spacer()
                Text(String(format: "%.2f 秒", draftDuration))
                    .fontWeight(.semibold).foregroundStyle(.indigo)
            }.font(.subheadline)
            HapticTimeline(events: draft)
            HStack(spacing: 14) {
                legend(Color.orange, "瞬态事件")
                legend(Color.teal, "持续事件")
                Spacer()
            }.font(.caption2).foregroundStyle(.secondary)
        }.cardStyle
    }

    private var draftDuration: Double { (draft.map { $0.endTime }.max() ?? 0) }

    @ViewBuilder
    private func legend(_ color: Color, _ text: String) -> some View {
        HStack(spacing: 5) {
            RoundedRectangle(cornerRadius: 2).fill(color).frame(width: 12, height: 8)
            Text(text)
        }
    }

    private var editorSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            sectionTitle("事件编辑器", icon: "slider.horizontal.3")
            HStack(spacing: 10) {
                addButton("添加瞬态", icon: "plus.circle.fill", kind: .transient)
                addButton("添加持续", icon: "plus.circle", kind: .continuous)
            }
            if draft.isEmpty {
                Text("还没有事件，点按上方按钮添加一个吧")
                    .font(.caption).foregroundStyle(.secondary)
            } else { eventList }
            editorControls
        }.cardStyle
    }

    @ViewBuilder
    private func addButton(_ title: String, icon: String, kind: HapticEvent.Kind) -> some View {
        let action = {
            let e = HapticEvent(kind: kind, time: nextStartTime,
                                intensity: kind == .transient ? 0.8 : 0.7,
                                sharpness: 0.6, duration: 0.25)
            draft.append(e)
            selectedID = e.id
        }
        if kind == .transient {
            Button(action: action) { Label(title, systemImage: icon).frame(maxWidth: .infinity) }
                .buttonStyle(.borderedProminent)
        } else {
            Button(action: action) { Label(title, systemImage: icon).frame(maxWidth: .infinity) }
                .buttonStyle(.bordered)
        }
    }

    private var eventList: some View {
        ForEach(draft) { event in
            HStack(spacing: 10) {
                Button { selectedID = event.id } label: {
                    HStack(spacing: 10) {
                        Image(systemName: event.kind == .transient ? "circle.fill" : "minus.full")
                            .foregroundStyle(event.kind == .transient ? .orange : .teal)
                        VStack(alignment: .leading, spacing: 2) {
                            Text("\(event.kind.title) · \(String(format: "%.2f", event.time))s")
                                .font(.subheadline.weight(.medium))
                            Text("强度 \(Int(event.intensity * 100))% · 锐度 \(Int(event.sharpness * 100))%")
                                .font(.caption2).foregroundStyle(.secondary)
                        }
                    }.padding(.vertical, 6)
                }.buttonStyle(.plain).foregroundStyle(.primary)
                Spacer()
                Button(role: .destructive) { deleteEvent(event) } label: {
                    Image(systemName: "trash")
                }.buttonStyle(.borderless)
            }.padding(.horizontal, 10).padding(.vertical, 6)
            .background(RoundedRectangle(cornerRadius: 12)
                .fill(selectedID == event.id ? Color.indigo.opacity(0.12)
                      : Color(.secondarySystemBackground)))
            .animation(.spring(response: 0.3), value: selectedID)
        }
    }

    private var selectedIndex: Int? {
        guard let id = selectedID else { return nil }
        return draft.firstIndex { $0.id == id }
    }

    private var editorControls: some View {
        Group {
            if let idx = selectedIndex {
                let event = draft[idx]
                VStack(alignment: .leading, spacing: 14) {
                    Divider()
                    HStack {
                        Text("正在编辑：\(event.kind.title)事件")
                            .font(.caption.weight(.semibold)).foregroundStyle(.indigo)
                        Spacer()
                        Button("取消选中") { selectedID = nil }.font(.caption)
                    }
                    Picker("类型", selection: $draft[idx].kind) {
                        ForEach(HapticEvent.Kind.allCases) { kind in
                            Text(kind.title).tag(kind)
                        }
                    }.pickerStyle(.segmented)
                    sliderRow("强度", Binding<Double>(
                        get: { Double(draft[idx].intensity) },
                        set: { draft[idx].intensity = Float($0) }),
                        "\(Int(event.intensity * 100))%")
                    sliderRow("锐度", Binding<Double>(
                        get: { Double(draft[idx].sharpness) },
                        set: { draft[idx].sharpness = Float($0) }),
                        "\(Int(event.sharpness * 100))%")
                    sliderRow("起始时间", Binding<Double>(
                        get: { draft[idx].time }, set: { draft[idx].time = $0 }),
                        String(format: "%.2fs", event.time), 0...3)
                    if event.kind == .continuous {
                        sliderRow("持续时长", Binding<Double>(
                            get: { draft[idx].duration }, set: { draft[idx].duration = $0 }),
                            String(format: "%.2fs", event.duration), 0.05...1.5)
                    }
                }
            }
        }
    }

    @ViewBuilder
    private func sliderRow(_ title: String, _ value: Binding<Double>,
                           _ display: String, _ range: ClosedRange<Double> = 0...1) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(title).font(.caption)
                Spacer()
                Text(display).font(.caption2).foregroundStyle(.secondary)
            }
            Slider(value: value, in: range, step: 0.01)
        }
    }

    private var nextStartTime: Double { (draft.map { $0.endTime }.max() ?? 0).rounded(.up) + 0.1 }
    private func deleteEvent(_ event: HapticEvent) {
        draft.removeAll { $0.id == event.id }
        if selectedID == event.id { selectedID = nil }
    }

    private var saveSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            sectionTitle("保存与导出", icon: "square.and.arrow.down")
            HStack {
                TextField("给模式起个名字", text: $patternName).textFieldStyle(.roundedBorder)
                Button { core.saveCustom(name: patternName, events: draft); patternName = "" } label: {
                    Label("保存", systemImage: "bookmark.fill")
                }.buttonStyle(.borderedProminent).disabled(draft.isEmpty)
            }
            Button {
                let mode = HapticMode(name: patternName.isEmpty ? "我的触感" : patternName,
                                      summary: "导出草稿", events: draft, isCustom: true)
                exportText = core.exportJSON(mode)
                showExport = true
            } label: {
                Label("导出当前编排为 JSON", systemImage: "doc.text").frame(maxWidth: .infinity)
            }.buttonStyle(.bordered).disabled(draft.isEmpty)
        }.cardStyle
    }

    private var customSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            sectionTitle("我的模式（\(core.customModes.count)）", icon: "folder")
            if core.customModes.isEmpty {
                Text("保存的自定义模式会出现在这里").font(.caption).foregroundStyle(.secondary)
            } else {
                ForEach(core.customModes) { mode in
                    HStack(spacing: 10) {
                        Button {
                            core.play(mode: mode); draft = mode.events
                            selectedID = draft.first?.id
                        } label: {
                            HStack(spacing: 10) {
                                Image(systemName: "hand.tap.fill").foregroundStyle(.indigo)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(mode.name).font(.subheadline.weight(.medium))
                                    Text(mode.summary).font(.caption2).foregroundStyle(.secondary)
                                }
                            }
                        }.buttonStyle(.plain).foregroundStyle(.primary)
                        Spacer()
                        Button { exportText = core.exportJSON(mode); showExport = true } label: {
                            Image(systemName: "square.and.arrow.up")
                        }.buttonStyle(.borderless)
                        Button(role: .destructive) { core.deleteCustom(id: mode.id) } label: {
                            Image(systemName: "trash")
                        }.buttonStyle(.borderless)
                    }.padding(12)
                    .background(Color(.secondarySystemBackground))
                    .clipShape(RoundedRectangle(cornerRadius: 12))
                }
            }
        }
    }

    @ViewBuilder
    private func sectionTitle(_ title: String, icon: String) -> some View {
        HStack(spacing: 6) {
            Image(systemName: icon).foregroundStyle(.indigo)
            Text(title).font(.headline)
        }
    }

    private var jsonSheet: some View {
        NavigationStack {
            VStack(spacing: 14) {
                TextEditor(text: .constant(exportText))
                    .font(.system(.caption, design: .monospaced)).padding(8)
                    .background(Color(.secondarySystemBackground))
                    .clipShape(RoundedRectangle(cornerRadius: 12))
                HStack(spacing: 12) {
                    Button {
                        UIPasteboard.general.string = exportText
                        core.statusMessage = "JSON 已复制到剪贴板"
                    } label: {
                        Label("复制", systemImage: "doc.on.doc").frame(maxWidth: .infinity)
                    }.buttonStyle(.borderedProminent)
                    Button { showFileExporter = true } label: {
                        Label("存为文件", systemImage: "folder").frame(maxWidth: .infinity)
                    }.buttonStyle(.bordered)
                }
            }.padding()
            .navigationTitle("导出 JSON").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("完成") { showExport = false }
                }
            }
        }
    }
}

private extension View {
    var cardStyle: some View {
        self.padding(14).background(.ultraThinMaterial)
            .clipShape(RoundedRectangle(cornerRadius: 16))
    }
}

// 时间轴：用 Path 绘制事件条，不使用 Canvas 文字
struct HapticTimeline: View {
    let events: [HapticEvent]
    private var totalDuration: Double { max(events.map { $0.endTime }.max() ?? 1, 1) }
    var body: some View {
        VStack(spacing: 4) {
            GeometryReader { geo in
                let width = geo.size.width
                ZStack(alignment: .topLeading) {
                    RoundedRectangle(cornerRadius: 8).fill(Color(.tertiarySystemBackground))
                    Path { path in
                        for i in 0...4 {
                            let x = (width - 8) * CGFloat(i) / 4 + 4
                            path.move(to: CGPoint(x: x, y: 6))
                            path.addLine(to: CGPoint(x: x, y: 54))
                        }
                    }.stroke(Color.gray.opacity(0.25), lineWidth: 1)
                    ForEach(events) { event in
                        eventBar(event, width: width)
                    }
                }
            }.frame(height: 60)
            HStack {
                Text("0s")
                Spacer()
                Text(String(format: "%.2fs", totalDuration))
            }.font(.caption2).foregroundStyle(.secondary)
        }
    }

    @ViewBuilder
    private func eventBar(_ event: HapticEvent, width: CGFloat) -> some View {
        let x = CGFloat(event.time / totalDuration) * (width - 8) + 4
        let barWidth = max(
            CGFloat(max(event.duration, 0.08) / totalDuration) * (width - 8), 5)
        let rect = CGRect(x: x, y: 13, width: barWidth, height: 34)
        let fillColor: Color = event.kind == .transient ? .orange : .teal
        Path { path in
            path.addRoundedRect(in: rect, cornerSize: CGSize(width: 4, height: 4))
        }
        .fill(fillColor)
        .opacity(0.9)
    }
}

struct HapticJSONDocument: FileDocument {
    static var readableContentTypes: [UTType] { [.json] }
    var text: String
    init(text: String) { self.text = text }
    init(configuration: ReadConfiguration) throws {
        self.text = String(data: configuration.file.regularFileContents ?? Data(),
                           encoding: .utf8) ?? ""
    }
    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        FileWrapper(regularFileWithContents: Data(text.utf8))
    }
}
