import Foundation
import SwiftUI
import UIKit
import PhotosUI

// MARK: - 直方图条形图

/// 用 Rectangle 绘制四段亮度直方图，文字用 Text 叠加，不在 Canvas 内绘制文字。
private struct ImageQAHistogramBars: View {
    let bins: [Int]
    private static let labels = ["暗", "中暗", "中亮", "亮"]

    init(bins: [Int]) {
        self.bins = bins
    }

    var body: some View {
        HStack(alignment: .bottom, spacing: 8) {
            ForEach(0..<4, id: \.self) { index in
                VStack(spacing: 4) {
                    Rectangle()
                        .fill(Color.accentColor.opacity(0.75))
                        .frame(height: barHeight(at: index))
                        .frame(maxWidth: .infinity)
                    Text(ImageQAHistogramBars.labels[index])
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
            }
        }
        .frame(height: 88)
    }

    private func barHeight(at index: Int) -> CGFloat {
        guard index >= 0, index < bins.count else { return 2 }
        return max(CGFloat(bins[index]) / 100.0 * 58.0, 2)
    }
}

// MARK: - 消息气泡

/// 单条问答消息卡片。
private struct ImageQAMessageBubble: View {
    let message: ImageQAMessage

    init(message: ImageQAMessage) {
        self.message = message
    }

    var body: some View {
        HStack(alignment: .top, spacing: 8) {
            Image(systemName: message.role == .user ? "person.circle.fill" : "brain")
                .foregroundStyle(message.role == .user ? Color.blue : Color.purple)
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 6) {
                    Text(message.role == .user ? "我" : "助手")
                        .font(.caption.weight(.semibold))
                    if message.role == .assistant, let source = message.source {
                        Text(source.label)
                            .font(.caption2)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(Capsule().fill(Color.secondary.opacity(0.15)))
                    }
                    Spacer(minLength: 0)
                }
                Text(message.text)
                    .font(.body)
                    .textSelection(.enabled)
            }
            Spacer(minLength: 0)
        }
        .padding(10)
        .background(
            RoundedRectangle(cornerRadius: 10)
                .fill(message.role == .user ? Color.blue.opacity(0.08) : Color.gray.opacity(0.10))
        )
    }
}

// MARK: - 历史记录

/// 历史会话列表：点按切换当前图片，左滑删除。
struct ImageQAHistoryView: View {
    @ObservedObject var core: ImageQACore
    @Environment(\.dismiss) private var dismiss

    init(core: ImageQACore) {
        self.core = core
    }

    var body: some View {
        NavigationStack {
            List {
                if core.store.sessions.isEmpty {
                    Text("暂无历史记录")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                } else {
                    ForEach(core.store.sessions) { session in
                        HStack(spacing: 10) {
                            Image(systemName: session.id == core.activeSession?.id
                                  ? "checkmark.circle.fill" : "circle")
                                .foregroundStyle(session.id == core.activeSession?.id
                                                 ? Color.accentColor : Color.secondary)
                            VStack(alignment: .leading, spacing: 3) {
                                Text(session.metadata.descriptionText)
                                    .font(.subheadline)
                                    .lineLimit(2)
                                Text("\(session.messages.count) 条问答 · "
                                     + "\(session.metadata.width)×\(session.metadata.height)")
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                            }
                        }
                        .contentShape(Rectangle())
                        .onTapGesture {
                            core.activateSession(id: session.id)
                            dismiss()
                        }
                    }
                    .onDelete { offsets in
                        let identifiers = offsets.compactMap { index in
                            return index < core.store.sessions.count ? core.store.sessions[index].id : nil
                        }
                        for identifier in identifiers {
                            core.deleteSession(id: identifier)
                        }
                    }
                }
            }
            .navigationTitle("历史记录")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("关闭") {
                        dismiss()
                    }
                }
            }
        }
    }
}

// MARK: - 主视图

/// 多模态图像问答工作坊入口，可无参初始化：ImageQAView()。
struct ImageQAView: View {
    @StateObject private var core = ImageQACore()
    @State private var selectedItem: PhotosPickerItem?
    @State private var questionText: String = ""
    @State private var showingHistory: Bool = false
    @State private var showingClearConfirm: Bool = false

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    imageSection
                    analysisSection
                    qaSection
                }
                .padding()
            }
            .navigationTitle("图像问答工作坊")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { toolbarContent }
            .sheet(isPresented: $showingHistory) {
                ImageQAHistoryView(core: core)
            }
            .alert("清空全部记录", isPresented: $showingClearConfirm) {
                Button("取消", role: .cancel) {}
                Button("清空", role: .destructive) {
                    core.clearAll()
                }
            } message: {
                Text("将删除所有图片文件、元数据与问答历史，此操作不可撤销。")
            }
        }
    }

    // MARK: 工具栏

    @ToolbarContentBuilder
    private var toolbarContent: some ToolbarContent {
        ToolbarItem(placement: .navigationBarTrailing) {
            Menu {
                Button {
                    showingHistory = true
                } label: {
                    Label("历史记录", systemImage: "clock.arrow.circlepath")
                }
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

    // MARK: 图片区

    @ViewBuilder
    private var imageSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            if let image = core.currentImage {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFit()
                    .frame(maxWidth: .infinity)
                    .frame(height: 260)
                    .background(Color.gray.opacity(0.08))
                    .clipped()
                    .cornerRadius(12)
            } else {
                ZStack {
                    RoundedRectangle(cornerRadius: 12)
                        .fill(Color.gray.opacity(0.10))
                    VStack(spacing: 8) {
                        Image(systemName: "photo.on.rectangle.angled")
                            .font(.system(size: 40))
                            .foregroundStyle(.secondary)
                        Text("尚未选择图片")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                        Text("选择后将在本地完成图像统计，不会上传原图")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                            .multilineTextAlignment(.center)
                    }
                    .padding()
                }
                .frame(height: 200)
            }

            PhotosPicker(selection: $selectedItem, matching: .images) {
                Label(core.currentImage == nil ? "从照片库选择图片" : "更换图片",
                      systemImage: "photo")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .onChange(of: selectedItem) { _, newItem in
                handleSelection(newItem)
            }

            if core.isAnalyzing {
                ProgressView("正在分析图像…")
            }
            if !core.statusText.isEmpty {
                Text(core.statusText)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .padding()
        .background(RoundedRectangle(cornerRadius: 14)
            .fill(Color(UIColor.secondarySystemBackground)))
    }

    /// 通过 PhotosPickerItem 的 itemProvider 异步加载 Data，并切回主线程更新状态。
    private func handleSelection(_ item: PhotosPickerItem?) {
        guard let item = item else { return }
        core.isAnalyzing = true
        core.statusText = "正在读取图片…"
        Task {
            do {
                let loaded = try await item.loadTransferable(type: Data.self)
                DispatchQueue.main.async {
                    core.isAnalyzing = false
                    if let data = loaded {
                        core.createSession(with: data)
                    } else {
                        core.statusText = "图片读取失败，请重新选择"
                    }
                    // 清空选择，保证可重复选中同一张图片。
                    selectedItem = nil
                }
            } catch {
                DispatchQueue.main.async {
                    core.isAnalyzing = false
                    core.statusText = "图片读取失败：" + error.localizedDescription
                    selectedItem = nil
                }
            }
        }
    }

    // MARK: 分析区

    @ViewBuilder
    private var analysisSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            Label("本地图像分析", systemImage: "wand.and.stars")
                .font(.headline)

            if let metadata = core.activeMetadata {
                Text(metadata.descriptionText)
                    .font(.body)
                    .fixedSize(horizontal: false, vertical: true)

                Divider()

                LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 10) {
                    statTile(title: "尺寸",
                             value: "\(metadata.width) × \(metadata.height)")
                    statTile(title: "主色调", value: metadata.dominantColorHex)
                    statTile(title: "平均色", value: metadata.averageColorHex)
                    statTile(title: "亮度",
                             value: "\(Int(metadata.brightness * 100))% · \(metadata.brightnessWord)")
                    statTile(title: "对比度",
                             value: "\(Int(metadata.contrast * 100))% · \(metadata.contrastWord)")
                    statTile(title: "直方图", value: metadata.histogramSummary)
                }

                ImageQAHistogramBars(bins: metadata.histogramBins)

                Text("分析时间：" + formatDate(metadata.analyzedAt))
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            } else {
                Text("选择图片后，将在此显示平均色、主色调、亮度、对比度、尺寸与直方图摘要。")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .padding()
        .background(RoundedRectangle(cornerRadius: 14)
            .fill(Color(UIColor.secondarySystemBackground)))
    }

    private func statTile(title: String, value: String) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(title)
                .font(.caption2)
                .foregroundStyle(.secondary)
            Text(value)
                .font(.subheadline.weight(.medium))
                .lineLimit(2)
                .minimumScaleFactor(0.8)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(8)
        .background(RoundedRectangle(cornerRadius: 8)
            .fill(Color(UIColor.tertiarySystemBackground)))
    }

    private func formatDate(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "zh_CN")
        formatter.dateStyle = .medium
        formatter.timeStyle = .short
        return formatter.string(from: date)
    }

    // MARK: 问答区

    @ViewBuilder
    private var qaSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            Label("图像问答", systemImage: "bubble.left.and.bubble.right")
                .font(.headline)

            if core.activeSession == nil {
                Text("请先选择一张图片，再围绕这张图提问。")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            } else {
                if core.activeMessages.isEmpty {
                    Text("试试问：这张图的主色调是什么？画面偏亮还是偏暗？")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                } else {
                    ForEach(core.activeMessages) { message in
                        ImageQAMessageBubble(message: message)
                    }
                }

                HStack(spacing: 8) {
                    TextField("就这张图提问…", text: $questionText)
                        .textFieldStyle(.roundedBorder)
                        .onSubmit {
                            sendQuestion()
                        }
                    Button {
                        sendQuestion()
                    } label: {
                        Image(systemName: "paperplane.fill")
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(core.isAnswering
                              || questionText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }

                if core.isAnswering {
                    ProgressView("正在生成回答…")
                }

                Text("优先调用匿名 API；网络不可用时自动降级为基于图像统计的本地模板回答。")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
        }
        .padding()
        .background(RoundedRectangle(cornerRadius: 14)
            .fill(Color(UIColor.secondarySystemBackground)))
    }

    private func sendQuestion() {
        let text = questionText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        questionText = ""
        core.appendUserMessage(text)
        core.isAnswering = true
        core.ask(question: text) { answer in
            core.isAnswering = false
            core.appendAssistantMessage(answer.text, source: answer.source)
        }
    }
}
