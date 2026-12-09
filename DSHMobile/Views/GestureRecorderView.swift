import Foundation
import SwiftUI
import UIKit
import CoreGraphics

// MARK: - 辅助类型

/// 导出格式选项。
enum GestureExportFormat: String, CaseIterable, Identifiable {
    case svg = "SVG"
    case json = "JSON"

    var id: String { return rawValue }
}

/// 导出面板的呈现目标。
struct GestureExportTarget: Identifiable {
    let id: UUID
    let trackID: UUID
    let format: GestureExportFormat

    init(trackID: UUID, format: GestureExportFormat) {
        self.id = UUID()
        self.trackID = trackID
        self.format = format
    }
}

/// 回放面板的选中目标。
struct GestureReplayTarget: Identifiable {
    let id: UUID
    let trackID: UUID

    init(trackID: UUID) {
        self.id = UUID()
        self.trackID = trackID
    }
}

// MARK: - 轨迹画布

/// 只负责用 Canvas 绘制路径与圆点，不绘制任何文字。
/// 文字提示一律由外部 overlay / Text 叠加，避免 SDK 重载不匹配。
struct GestureTrackCanvas: View {
    let points: [GesturePoint]
    let color: Color
    let lineWidth: CGFloat
    let showDots: Bool

    var body: some View {
        Canvas { context, size in
            if size.width <= 0 || size.height <= 0 { return }
            if points.isEmpty { return }

            var path = Path()
            for (index, point) in points.enumerated() {
                let location = CGPoint(x: point.x * size.width,
                                       y: point.y * size.height)
                if index == 0 {
                    path.move(to: location)
                } else {
                    path.addLine(to: location)
                }
            }
            context.stroke(path, with: .color(color), lineWidth: lineWidth)

            if showDots {
                let radius: CGFloat = 2.5
                for point in points {
                    let location = CGPoint(x: point.x * size.width,
                                           y: point.y * size.height)
                    let rect = CGRect(x: location.x - radius,
                                      y: location.y - radius,
                                      width: radius * 2,
                                      height: radius * 2)
                    context.fill(Path(ellipseIn: rect), with: .color(color.opacity(0.45)))
                }
            }
        }
    }
}

// MARK: - 主视图

/// 手势轨迹录放实验室入口，可无参初始化：GestureRecorderView()。
struct GestureRecorderView: View {
    @StateObject private var core = GestureRecorderCore()

    @State private var exportTarget: GestureExportTarget? = nil
    @State private var exportText: String = ""
    @State private var renameTargetID: UUID? = nil
    @State private var renameText: String = ""
    @State private var replayTarget: GestureReplayTarget? = nil
    @State private var replayStartDate: Date = Date()
    @State private var speed: Double = 1.0
    @State private var isLooping: Bool = false
    @State private var showingClearConfirm: Bool = false

    /// 录制与回放画布高度。
    private let canvasHeight: CGFloat = 240

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    recordCard
                    if let track = replayTrack {
                        replayCard(track: track)
                    }
                    trackListCard
                }
                .padding()
            }
            .navigationTitle("手势轨迹录放")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Menu {
                        Button {
                            exportText = core.allTracksJSON()
                            exportTarget = GestureExportTarget(trackID: UUID(), format: .json)
                        } label: {
                            Label("导出全部 JSON", systemImage: "square.and.arrow.up")
                        }
                        Divider()
                        Button(role: .destructive) {
                            showingClearConfirm = true
                        } label: {
                            Label("清空全部", systemImage: "trash")
                        }
                    } label: {
                        Image(systemName: "ellipsis.circle")
                    }
                }
            }
            .sheet(item: $exportTarget) { target in
                exportSheet(target: target)
            }
            .alert("重命名轨迹", isPresented: Binding(
                get: { return renameTargetID != nil },
                set: { if !$0 { renameTargetID = nil } }
            )) {
                TextField("轨迹名称", text: $renameText)
                Button("取消", role: .cancel) {
                    renameTargetID = nil
                }
                Button("保存") {
                    if let identifier = renameTargetID {
                        core.renameTrack(id: identifier, to: renameText)
                    }
                    renameTargetID = nil
                }
            } message: {
                Text("输入新的轨迹名称。")
            }
            .alert("清空轨迹", isPresented: $showingClearConfirm) {
                Button("取消", role: .cancel) {}
                Button("清空", role: .destructive) {
                    core.clearAllTracks()
                    replayTarget = nil
                }
            } message: {
                Text("将删除全部已保存轨迹，此操作不可撤销。")
            }
        }
    }

    // MARK: 录制区

    private var recordCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Label("轨迹录制", systemImage: "hand.draw")
                    .font(.headline)
                Spacer()
                statusBadge
            }

            GeometryReader { geo in
                let size = geo.size
                ZStack {
                    RoundedRectangle(cornerRadius: 14)
                        .fill(Color.gray.opacity(0.12))
                    GestureTrackCanvas(points: core.livePoints,
                                       color: .blue,
                                       lineWidth: 3,
                                       showDots: true)
                        .padding(12)
                    if core.livePoints.isEmpty {
                        Text(core.isRecording ? "在画布上拖动开始描绘" : "点击“开始录制”后在画布上拖动")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                .overlay(
                    RoundedRectangle(cornerRadius: 14)
                        .stroke(core.isRecording ? Color.blue.opacity(0.6) : Color.gray.opacity(0.25),
                                lineWidth: core.isRecording ? 2 : 1)
                )
                .contentShape(Rectangle())
                .gesture(
                    DragGesture(minimumDistance: 0, coordinateSpace: .local)
                        .onChanged { value in
                            guard core.isRecording, !core.isPaused else { return }
                            guard size.width > 0, size.height > 0 else { return }
                            let inset: CGFloat = 12
                            let usableWidth = max(size.width - inset * 2, 1)
                            let usableHeight = max(size.height - inset * 2, 1)
                            let nx = Double((value.location.x - inset) / usableWidth)
                            let ny = Double((value.location.y - inset) / usableHeight)
                            core.recordPoint(x: nx, y: ny)
                        }
                )
            }
            .frame(height: canvasHeight)

            recordControls

            if core.isRecording {
                Text("已采样 \(core.livePoints.count) 点 · \(String(format: "%.1f", core.elapsedSeconds())) 秒")
                    .font(.caption)
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
            }
        }
        .padding(12)
        .background(RoundedRectangle(cornerRadius: 16).fill(Color.gray.opacity(0.08)))
    }

    /// 录制状态标记。
    private var statusBadge: some View {
        let text: String
        let color: Color
        if core.isRecording {
            if core.isPaused {
                text = "已暂停"
                color = .orange
            } else {
                text = "录制中"
                color = .red
            }
        } else {
            text = "待机"
            color = .secondary
        }
        return HStack(spacing: 5) {
            Circle()
                .fill(color)
                .frame(width: 8, height: 8)
            Text(text)
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }

    /// 录制按钮组。
    private var recordControls: some View {
        HStack(spacing: 10) {
            if !core.isRecording {
                Button {
                    core.startRecording()
                } label: {
                    Label("开始录制", systemImage: "record.circle")
                }
                .buttonStyle(.borderedProminent)
            } else {
                if core.isPaused {
                    Button {
                        core.resumeRecording()
                    } label: {
                        Label("继续", systemImage: "play.fill")
                    }
                    .buttonStyle(.bordered)
                } else {
                    Button {
                        core.pauseRecording()
                    } label: {
                        Label("暂停", systemImage: "pause.fill")
                    }
                    .buttonStyle(.bordered)
                }

                Button {
                    finishRecording()
                } label: {
                    Label("结束并保存", systemImage: "checkmark.circle")
                }
                .buttonStyle(.borderedProminent)

                Button(role: .destructive) {
                    core.cancelRecording()
                } label: {
                    Label("取消", systemImage: "xmark.circle")
                }
                .buttonStyle(.bordered)
            }
            Spacer(minLength: 0)
        }
    }

    /// 结束录制并按时间戳生成默认名称。
    private func finishRecording() {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "zh_CN")
        formatter.dateFormat = "HH:mm:ss"
        let suggested = "轨迹 " + formatter.string(from: Date())
        if let track = core.finishRecording(name: suggested) {
            replayTarget = GestureReplayTarget(trackID: track.id)
            replayStartDate = Date()
        }
    }

    // MARK: 回放区

    /// 当前选中的回放轨迹。
    private var replayTrack: GestureTrack? {
        guard let target = replayTarget else { return nil }
        return core.track(withID: target.trackID)
    }

    /// 回放区；使用 TimelineView 按时间戳逐点还原，支持倍速与循环。
    private func replayCard(track: GestureTrack) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Label("轨迹回放", systemImage: "play.rectangle")
                    .font(.headline)
                Spacer()
                Button {
                    replayTarget = nil
                } label: {
                    Image(systemName: "xmark.circle.fill")
                }
                .buttonStyle(.plain)
            }

            TimelineView(.animation) { timeline in
                let elapsed = replayElapsed(track: track, now: timeline.date)
                let count = core.visiblePointCount(for: track, elapsedSeconds: elapsed)
                VStack(spacing: 8) {
                    ZStack {
                        RoundedRectangle(cornerRadius: 12)
                            .fill(Color.gray.opacity(0.12))
                        GestureTrackCanvas(points: Array(track.points.prefix(count)),
                                           color: .green,
                                           lineWidth: 3,
                                           showDots: true)
                            .padding(12)
                        if count == 0 {
                            Text("等待回放")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                    .overlay(
                        RoundedRectangle(cornerRadius: 12)
                            .stroke(Color.green.opacity(0.4), lineWidth: 1)
                    )
                    HStack {
                        Text(String(format: "%.1f / %.1f 秒", elapsed, track.duration))
                            .font(.caption)
                            .monospacedDigit()
                            .foregroundStyle(.secondary)
                        Spacer()
                        Text("\(count) / \(track.points.count) 点")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
            }
            .frame(height: canvasHeight + 40)

            HStack(spacing: 12) {
                Picker("倍速", selection: $speed) {
                    Text("0.5x").tag(0.5)
                    Text("1x").tag(1.0)
                    Text("2x").tag(2.0)
                }
                .pickerStyle(.segmented)
                Toggle("循环", isOn: $isLooping)
                    .font(.caption)
            }

            HStack(spacing: 10) {
                Button {
                    replayStartDate = Date()
                } label: {
                    Label("重新播放", systemImage: "arrow.counterclockwise")
                }
                .buttonStyle(.bordered)
                Spacer(minLength: 0)
            }
        }
        .padding(12)
        .background(RoundedRectangle(cornerRadius: 16).fill(Color.gray.opacity(0.08)))
    }

    /// 根据倍速与循环设置计算已播放秒数。
    private func replayElapsed(track: GestureTrack, now: Date) -> Double {
        let raw = max(0, now.timeIntervalSince(replayStartDate) * speed)
        if isLooping {
            let span = max(track.duration, 0.1)
            return raw.truncatingRemainder(dividingBy: span)
        }
        return min(raw, track.duration)
    }

    // MARK: 轨迹列表

    private var trackListCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Label("轨迹列表", systemImage: "list.bullet")
                    .font(.headline)
                Spacer()
                if !core.store.tracks.isEmpty {
                    Button("清空") {
                        showingClearConfirm = true
                    }
                    .font(.caption)
                    .buttonStyle(.bordered)
                }
            }

            if core.store.tracks.isEmpty {
                Text("还没有保存的轨迹，先录制一条吧。")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, minHeight: 72)
                    .background(RoundedRectangle(cornerRadius: 12).fill(Color.gray.opacity(0.10)))
            } else {
                ForEach(core.store.tracks) { track in
                    trackRow(track: track)
                }
            }
        }
        .padding(12)
        .background(RoundedRectangle(cornerRadius: 16).fill(Color.gray.opacity(0.08)))
    }

    /// 单条轨迹行：显示时长、点数与缩略描述。
    private func trackRow(track: GestureTrack) -> some View {
        HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 4) {
                Text(track.name)
                    .font(.subheadline.weight(.semibold))
                    .lineLimit(1)
                Text(core.durationText(for: track) + " · \(track.pointCountText)")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                Text(core.summaryText(for: track))
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            Spacer(minLength: 0)
            Button {
                openExport(track: track, format: .svg)
            } label: {
                Image(systemName: "square.and.arrow.up")
            }
            .buttonStyle(.borderless)
        }
        .padding(10)
        .background(RoundedRectangle(cornerRadius: 10).fill(Color.gray.opacity(0.10)))
        .contentShape(Rectangle())
        .onTapGesture {
            replayTarget = GestureReplayTarget(trackID: track.id)
            replayStartDate = Date()
        }
        .contextMenu {
            Button {
                replayTarget = GestureReplayTarget(trackID: track.id)
                replayStartDate = Date()
            } label: {
                Label("回放", systemImage: "play.rectangle")
            }
            Button {
                renameTargetID = track.id
                renameText = track.name
            } label: {
                Label("重命名", systemImage: "pencil")
            }
            Button {
                openExport(track: track, format: .svg)
            } label: {
                Label("导出 SVG", systemImage: "square.and.arrow.up")
            }
            Button {
                openExport(track: track, format: .json)
            } label: {
                Label("导出 JSON", systemImage: "doc.text")
            }
            Divider()
            Button(role: .destructive) {
                core.deleteTrack(id: track.id)
                if replayTarget?.trackID == track.id {
                    replayTarget = nil
                }
            } label: {
                Label("删除", systemImage: "trash")
            }
        }
    }

    // MARK: 导出

    /// 准备导出文本并呈现面板。
    private func openExport(track: GestureTrack, format: GestureExportFormat) {
        if format == .svg {
            exportText = core.svgDocument(for: track)
        } else {
            exportText = core.jsonText(for: track)
        }
        exportTarget = GestureExportTarget(trackID: track.id, format: format)
    }

    /// 导出面板：只读文本 + 复制到剪贴板，全部本地完成。
    private func exportSheet(target: GestureExportTarget) -> some View {
        NavigationStack {
            VStack(spacing: 12) {
                Text(target.format.rawValue + " 导出内容")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                TextEditor(text: $exportText)
                    .font(.system(size: 12, design: .monospaced))
                    .overlay(
                        RoundedRectangle(cornerRadius: 8)
                            .stroke(Color.gray.opacity(0.3), lineWidth: 1)
                    )
                HStack {
                    Button {
                        UIPasteboard.general.string = exportText
                    } label: {
                        Label("复制", systemImage: "doc.on.doc")
                    }
                    .buttonStyle(.borderedProminent)
                    Spacer(minLength: 0)
                }
            }
            .padding()
            .navigationTitle("导出轨迹")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("完成") {
                        exportTarget = nil
                    }
                }
            }
        }
    }
}
