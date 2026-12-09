import Foundation
import SwiftUI
import PhotosUI
import UIKit

// MARK: - 编辑目标

/// 剪辑点编辑表单的呈现目标；marker 为 nil 表示新增。
struct VideoCutMarkerEditorTarget: Identifiable {
    let id = UUID()
    let marker: VideoCutMarker?
}

/// 区间编辑表单的呈现目标；segment 为 nil 表示新增。
struct VideoCutSegmentEditorTarget: Identifiable {
    let id = UUID()
    let segment: VideoCutSegment?
}

// MARK: - 元信息卡片

/// 顶部卡片：缩略图 + 时长 / 分辨率 / 帧率 / 方向。
struct VideoCutMetaSummaryView: View {
    let meta: VideoCutMeta
    let thumbnail: UIImage?

    var body: some View {
        HStack(spacing: 12) {
            if let image = thumbnail {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFill()
                    .frame(width: 96, height: 64)
                    .clipShape(RoundedRectangle(cornerRadius: 8))
            } else {
                RoundedRectangle(cornerRadius: 8)
                    .fill(Color.gray.opacity(0.15))
                    .frame(width: 96, height: 64)
                    .overlay(
                        Image(systemName: "film")
                            .foregroundStyle(.secondary)
                    )
            }

            VStack(alignment: .leading, spacing: 4) {
                Text(meta.displayName)
                    .font(.subheadline.weight(.semibold))
                    .lineLimit(1)
                Text("时长 \(meta.durationText)")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Text("\(meta.resolutionText) · \(meta.frameRateText)")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Text("方向 \(meta.orientationText)")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
        }
        .padding(10)
        .background(
            RoundedRectangle(cornerRadius: 12)
                .fill(Color(uiColor: .secondarySystemBackground))
        )
    }
}

// MARK: - 时间轴（Canvas 只画形状，文字用 overlay）

/// 时间轴轨道 + 剪辑点标记 + 纳入区间高亮。
/// 注意：Canvas 内不绘制任何文字，刻度时间文案由外层 Text 叠加。
struct VideoCutTimelineCanvas: View {
    let duration: Double
    let markers: [VideoCutMarker]
    let segments: [VideoCutSegment]

    var body: some View {
        Canvas { context, size in
            let inset: CGFloat = 12
            let usableWidth = max(size.width - inset * 2, 1)
            let centerY = size.height * 0.52
            let track = CGRect(x: inset, y: centerY - 7, width: usableWidth, height: 14)

            // 轨道底槽
            context.fill(Path(roundedRect: track, cornerRadius: 7),
                         with: .color(Color.gray.opacity(0.25)))

            // 11 条刻度线（只画形状）
            for index in 0...10 {
                let x = track.minX + track.width * CGFloat(index) / 10.0
                var tick = Path()
                tick.move(to: CGPoint(x: x, y: centerY - 14))
                tick.addLine(to: CGPoint(x: x, y: centerY + 14))
                context.stroke(tick,
                               with: .color(Color.secondary.opacity(0.35)),
                               lineWidth: 1)
            }

            // 纳入成片的区间高亮条
            for segment in segments where segment.isIncluded {
                let startRatio = duration > 0 ? CGFloat(segment.startSeconds / duration) : 0
                let endRatio = duration > 0 ? CGFloat(segment.endSeconds / duration) : 0
                let x1 = track.minX + track.width * min(max(startRatio, 0), 1)
                let x2 = track.minX + track.width * min(max(endRatio, 0), 1)
                let bar = CGRect(x: x1, y: centerY - 4, width: max(x2 - x1, 2), height: 8)
                context.fill(Path(roundedRect: bar, cornerRadius: 4),
                             with: .color(Color.blue))
            }

            // 剪辑点标记（竖直短条）
            for marker in markers {
                let ratio = duration > 0 ? CGFloat(marker.timeSeconds / duration) : 0
                let x = track.minX + track.width * min(max(ratio, 0), 1)
                let markerRect = CGRect(x: x - 3, y: centerY - 22, width: 6, height: 44)
                context.fill(Path(roundedRect: markerRect, cornerRadius: 3),
                             with: .color(Color.orange))
            }
        }
        .frame(height: 96)
        .overlay(alignment: .top) {
            HStack {
                Text("00:00")
                    .font(.caption2)
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
                Spacer()
                Text(VideoCutTime.format(duration))
                    .font(.caption2)
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
            }
            .padding(.horizontal, 4)
        }
        .background(
            RoundedRectangle(cornerRadius: 10)
                .fill(Color(uiColor: .secondarySystemBackground))
        )
    }
}

// MARK: - 列表行

/// 剪辑点行。
struct VideoCutMarkerRow: View {
    let marker: VideoCutMarker
    let onEdit: () -> Void
    let onDelete: () -> Void

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: "bookmark.fill")
                .foregroundStyle(.orange)
            VStack(alignment: .leading, spacing: 2) {
                Text(marker.label.isEmpty ? "剪辑点" : marker.label)
                    .font(.subheadline)
                Text(marker.timeText)
                    .font(.caption2)
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
            Button(action: onEdit) {
                Image(systemName: "pencil")
                    .frame(width: 28, height: 28)
            }
            .buttonStyle(.borderless)
            Button(action: onDelete) {
                Image(systemName: "trash")
                    .foregroundStyle(.red)
                    .frame(width: 28, height: 28)
            }
            .buttonStyle(.borderless)
        }
        .padding(.vertical, 4)
    }
}

/// 裁剪区间行。
struct VideoCutSegmentRow: View {
    let segment: VideoCutSegment
    let onToggle: () -> Void
    let onEdit: () -> Void
    let onDelete: () -> Void

    var body: some View {
        HStack(spacing: 8) {
            Button(action: onToggle) {
                Image(systemName: segment.isIncluded ? "checkmark.circle.fill" : "circle")
                    .foregroundStyle(segment.isIncluded ? Color.blue : Color.secondary)
                    .frame(width: 28, height: 28)
            }
            .buttonStyle(.borderless)

            VStack(alignment: .leading, spacing: 2) {
                Text(segment.title.isEmpty ? "未命名区间" : segment.title)
                    .font(.subheadline)
                Text(segment.rangeText + " · " + VideoCutTime.precise(segment.durationSeconds))
                    .font(.caption2)
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
            Button(action: onEdit) {
                Image(systemName: "pencil")
                    .frame(width: 28, height: 28)
            }
            .buttonStyle(.borderless)
            Button(action: onDelete) {
                Image(systemName: "trash")
                    .foregroundStyle(.red)
                    .frame(width: 28, height: 28)
            }
            .buttonStyle(.borderless)
        }
        .padding(.vertical, 4)
        .opacity(segment.isIncluded ? 1.0 : 0.6)
    }
}

// MARK: - 编辑表单

/// 剪辑点新增 / 编辑表单。
struct VideoCutMarkerEditorView: View {
    let target: VideoCutMarkerEditorTarget
    let core: VideoCutStudioCore

    @Environment(\.dismiss) private var dismiss
    @State private var seconds: Double
    @State private var label: String

    init(target: VideoCutMarkerEditorTarget, core: VideoCutStudioCore) {
        self.target = target
        self.core = core
        let upper = max(core.meta?.durationSeconds ?? 0, 1)
        if let marker = target.marker {
            _seconds = State(initialValue: min(max(marker.timeSeconds, 0), upper))
            _label = State(initialValue: marker.label)
        } else {
            _seconds = State(initialValue: 0)
            _label = State(initialValue: "")
        }
    }

    /// 时钟范围，保证 Slider 的区间下界小于上界。
    private var range: ClosedRange<Double> {
        return 0...max(core.meta?.durationSeconds ?? 0, 1)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("剪辑点位置") {
                    Slider(value: $seconds, in: range, step: 0.1)
                    Text("时间：\(VideoCutTime.format(seconds))（\(VideoCutTime.precise(seconds))）")
                        .font(.caption)
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                }
                Section("标记名称") {
                    TextField("例如：片头结束", text: $label)
                }
            }
            .navigationTitle(target.marker == nil ? "添加剪辑点" : "编辑剪辑点")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("保存") {
                        if let marker = target.marker {
                            core.updateMarker(id: marker.id, seconds: seconds, label: label)
                        } else {
                            core.addMarker(at: seconds, label: label)
                        }
                        dismiss()
                    }
                }
            }
        }
    }
}

/// 裁剪区间新增 / 编辑表单。
struct VideoCutSegmentEditorView: View {
    let target: VideoCutSegmentEditorTarget
    let core: VideoCutStudioCore

    @Environment(\.dismiss) private var dismiss
    @State private var start: Double
    @State private var end: Double
    @State private var title: String
    @State private var included: Bool

    init(target: VideoCutSegmentEditorTarget, core: VideoCutStudioCore) {
        self.target = target
        self.core = core
        let upper = max(core.meta?.durationSeconds ?? 0, 1)
        if let segment = target.segment {
            _start = State(initialValue: min(max(segment.startSeconds, 0), upper))
            _end = State(initialValue: min(max(segment.endSeconds, 0), upper))
            _title = State(initialValue: segment.title)
            _included = State(initialValue: segment.isIncluded)
        } else {
            _start = State(initialValue: 0)
            _end = State(initialValue: upper)
            _title = State(initialValue: "")
            _included = State(initialValue: true)
        }
    }

    private var range: ClosedRange<Double> {
        return 0...max(core.meta?.durationSeconds ?? 1, 1)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("区间范围") {
                    Slider(value: $start, in: range, step: 0.1)
                    Text("起点 \(VideoCutTime.format(start))")
                        .font(.caption)
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                    Slider(value: $end, in: range, step: 0.1)
                    Text("终点 \(VideoCutTime.format(end))")
                        .font(.caption)
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                }
                Section("区间信息") {
                    TextField("片段名称", text: $title)
                    Toggle("纳入成片", isOn: $included)
                }
                if let segment = target.segment {
                    Section {
                        Button(role: .destructive) {
                            core.deleteSegment(id: segment.id)
                            dismiss()
                        } label: {
                            Label("删除此区间", systemImage: "trash")
                        }
                    }
                }
            }
            .navigationTitle(target.segment == nil ? "新增区间" : "编辑区间")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("保存") { save() }
                }
            }
        }
    }

    /// 保存当前编辑结果。
    private func save() {
        if let segment = target.segment {
            core.updateSegment(id: segment.id,
                               start: start,
                               end: end,
                               title: title,
                               isIncluded: included)
        } else {
            core.addSegment(start: start, end: end, title: title, isIncluded: included)
        }
        dismiss()
    }
}

// MARK: - 主视图

/// 视频剪辑工作台：选视频 → 读元信息 / 抽帧 → 标记剪辑点 → 管理区间 → 本地持久化。
/// 仅管理元信息与剪辑方案，不执行真实视频导出。
/// 可无参初始化：VideoCutStudioView()
struct VideoCutStudioView: View {
    @StateObject private var core = VideoCutStudioCore()

    @State private var pickerItem: PhotosPickerItem? = nil
    @State private var markerEditor: VideoCutMarkerEditorTarget? = nil
    @State private var segmentEditor: VideoCutSegmentEditorTarget? = nil
    @State private var playhead: Double = 0

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    pickBar

                    if core.isLoading {
                        ProgressView("正在分析视频...")
                    }

                    if let meta = core.meta {
                        VideoCutMetaSummaryView(meta: meta, thumbnail: core.thumbnail)
                        summaryBar
                        timelineSection
                        markerSection
                        segmentSection
                    } else {
                        emptyState
                    }

                    if !core.statusMessage.isEmpty {
                        Text(core.statusMessage)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                .padding()
            }
            .navigationTitle("视频剪辑工作台")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { toolbarContent }
            .sheet(item: $markerEditor) { target in
                VideoCutMarkerEditorView(target: target, core: core)
            }
            .sheet(item: $segmentEditor) { target in
                VideoCutSegmentEditorView(target: target, core: core)
            }
            .onChange(of: pickerItem) { newItem in
                guard let item = newItem else { return }
                Task {
                    await core.loadVideo(from: item)
                    await MainActor.run { pickerItem = nil }
                }
            }
        }
    }

    // MARK: 选择视频

    private var pickBar: some View {
        HStack(spacing: 10) {
            PhotosPicker(selection: $pickerItem, matching: .videos) {
                Label("选择视频", systemImage: "film")
                    .font(.subheadline.weight(.medium))
            }
            Spacer(minLength: 0)
            if core.meta != nil {
                Button(role: .destructive) {
                    core.resetAll()
                } label: {
                    Label("清空", systemImage: "trash")
                }
                .buttonStyle(.bordered)
            }
        }
    }

    // MARK: 统计栏

    private var summaryBar: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text("成片总时长")
                    .font(.subheadline.weight(.medium))
                Spacer()
                Text(core.totalDurationText)
                    .font(.headline)
                    .monospacedDigit()
                    .foregroundStyle(.blue)
            }
            HStack {
                Text("剪辑点 \(core.markers.count) 个 · 区间 \(core.segments.count) 个")
                Spacer()
                Text("原始 \(core.meta?.durationText ?? "00:00")")
            }
            .font(.caption)
            .foregroundStyle(.secondary)
        }
        .padding(12)
        .background(
            RoundedRectangle(cornerRadius: 12)
                .fill(Color(uiColor: .secondarySystemBackground))
        )
    }

    // MARK: 时间轴与操作

    private var timelineSection: some View {
        let upper = max(core.meta?.durationSeconds ?? 1, 1)
        return VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("时间轴预览")
                    .font(.subheadline.weight(.semibold))
                Spacer()
                Button("在播放头添加剪辑点") {
                    core.addMarker(at: playhead, label: "播放头标记")
                }
                .font(.caption)
                .buttonStyle(.bordered)
            }

            VideoCutTimelineCanvas(duration: core.meta?.durationSeconds ?? 0,
                                   markers: core.markers,
                                   segments: core.segments)

            Slider(value: $playhead, in: 0...upper, step: 0.1)
            HStack {
                Text("播放头 \(VideoCutTime.format(playhead))")
                    .font(.caption2)
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
            }

            HStack(spacing: 8) {
                Button("由剪辑点生成区间") {
                    core.generateSegmentsFromMarkers()
                }
                .buttonStyle(.bordered)
                Button("添加区间") {
                    segmentEditor = VideoCutSegmentEditorTarget(segment: nil)
                }
                .buttonStyle(.bordered)
                Button("添加剪辑点") {
                    markerEditor = VideoCutMarkerEditorTarget(marker: nil)
                }
                .buttonStyle(.borderedProminent)
            }
            .font(.caption)
        }
    }

    // MARK: 剪辑点列表

    private var markerSection: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("剪辑点列表")
                .font(.subheadline.weight(.semibold))
            if core.markers.isEmpty {
                Text("暂无剪辑点，可拖动播放头后点击“添加剪辑点”。")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            } else {
                ForEach(core.markers) { marker in
                    VideoCutMarkerRow(
                        marker: marker,
                        onEdit: {
                            markerEditor = VideoCutMarkerEditorTarget(marker: marker)
                        },
                        onDelete: {
                            core.deleteMarker(id: marker.id)
                        }
                    )
                }
            }
        }
    }

    // MARK: 区间列表

    private var segmentSection: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("裁剪区间")
                .font(.subheadline.weight(.semibold))
            if core.segments.isEmpty {
                Text("暂无区间；可先添加剪辑点再一键生成，或直接手动添加。")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            } else {
                ForEach(core.segments) { segment in
                    VideoCutSegmentRow(
                        segment: segment,
                        onToggle: {
                            core.toggleSegment(id: segment.id)
                        },
                        onEdit: {
                            segmentEditor = VideoCutSegmentEditorTarget(segment: segment)
                        },
                        onDelete: {
                            core.deleteSegment(id: segment.id)
                        }
                    )
                }
            }
        }
    }

    // MARK: 空状态

    private var emptyState: some View {
        VStack(spacing: 10) {
            Image(systemName: "film")
                .font(.system(size: 40))
                .foregroundStyle(.secondary)
            Text("还没有载入视频")
                .font(.headline)
            Text("点击上方“选择视频”从相册挑选一段视频。本模块只管理元信息与剪辑方案，不导出成片。")
                .font(.caption)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 40)
    }

    // MARK: 工具栏

    @ToolbarContentBuilder
    private var toolbarContent: some ToolbarContent {
        ToolbarItem(placement: .navigationBarTrailing) {
            Menu {
                Button {
                    markerEditor = VideoCutMarkerEditorTarget(marker: nil)
                } label: {
                    Label("新增剪辑点", systemImage: "bookmark")
                }
                Button {
                    segmentEditor = VideoCutSegmentEditorTarget(segment: nil)
                } label: {
                    Label("新增区间", systemImage: "scissors")
                }
                Divider()
                Button(role: .destructive) {
                    core.clearMarkers()
                } label: {
                    Label("清空剪辑点", systemImage: "trash")
                }
                Button(role: .destructive) {
                    core.clearSegments()
                } label: {
                    Label("清空区间", systemImage: "trash")
                }
            } label: {
                Image(systemName: "ellipsis.circle")
            }
        }
    }
}
