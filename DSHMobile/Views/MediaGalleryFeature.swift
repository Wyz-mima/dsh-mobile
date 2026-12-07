import Foundation
import SwiftUI
import UIKit
import Photos

// MARK: - 媒体画廊 / 批量保存与分享（独立功能包，不改动工程原文件）
// 复用：MediaAttachment + MediaAttachmentView + ZoomableImageView + ImageUtils.comparisonImage。
// 用途：把会话里 AI 返回的图片/音频/视频产物集中浏览、多选、放大、保存相册、系统分享、拼对比图。

enum MediaExportService {

    /// 读取附件的真实数据：优先内联 base64，其次 data URI / 本地文件 / 远程 URL。
    static func data(for att: MediaAttachment) async -> Data? {
        if !att.base64.isEmpty { return Data(base64Encoded: att.base64) }
        guard let u = att.loadURL else { return nil }
        if u.scheme?.lowercased() == "data" {
            let b64 = u.absoluteString.split(separator: ",").last.map(String.init) ?? ""
            return Data(base64Encoded: b64)
        }
        if u.isFileURL { return try? Data(contentsOf: u) }
        if let (d, _) = try? await URLSession.shared.data(from: u) { return d }
        return nil
    }

    /// 批量保存图片/视频到相册，返回（成功数, 失败数）。
    static func saveToPhotos(_ atts: [MediaAttachment]) async -> (saved: Int, failed: Int) {
        let status = await PHPhotoLibrary.requestAuthorization(for: .addOnly)
        guard status == .authorized || status == .limited else { return (0, atts.count) }
        var saved = 0, failed = 0
        for att in atts where att.kind == .image || att.kind == .video {
            guard let data = await data(for: att) else { failed += 1; continue }
            do {
                try await PHPhotoLibrary.shared().performChanges {
                    if att.kind == .image, let img = UIImage(data: data) {
                        PHAssetChangeRequest.creationRequestForAsset(from: img)
                    } else if att.kind == .video {
                        let tmp = FileManager.default.temporaryDirectory
                            .appendingPathComponent("dsh-gallery-\(UUID().uuidString).\(ext(for: att))")
                        if (try? data.write(to: tmp)) != nil {
                            PHAssetChangeRequest.creationRequestForAssetFromVideo(atFileURL: tmp)
                        }
                    }
                }
                saved += 1
            } catch {
                failed += 1
            }
        }
        return (saved, failed)
    }

    static func saveUIImage(_ image: UIImage) async -> Bool {
        let status = await PHPhotoLibrary.requestAuthorization(for: .addOnly)
        guard status == .authorized || status == .limited else { return false }
        do {
            try await PHPhotoLibrary.shared().performChanges {
                PHAssetChangeRequest.creationRequestForAsset(from: image)
            }
            return true
        } catch { return false }
    }

    /// 生成 UIActivityViewController 的分享项：图片给 UIImage，其它给临时文件 URL。
    static func shareItems(_ atts: [MediaAttachment]) async -> [Any] {
        var items: [Any] = []
        for att in atts {
            guard let data = await data(for: att) else { continue }
            if att.kind == .image, let img = UIImage(data: data) {
                items.append(img)
                continue
            }
            let url = FileManager.default.temporaryDirectory
                .appendingPathComponent("dsh-share-\(UUID().uuidString).\(ext(for: att))")
            if (try? data.write(to: url)) != nil { items.append(url) }
        }
        return items
    }

    private static func ext(for att: MediaAttachment) -> String {
        if !att.name.isEmpty {
            let e = (att.name as NSString).pathExtension.lowercased()
            if !e.isEmpty { return e }
        }
        switch att.kind {
        case .image: return "jpg"
        case .video: return "mp4"
        case .audio: return "mp3"
        case .file: return "bin"
        }
    }
}

struct ActivityView: UIViewControllerRepresentable {
    let items: [Any]
    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: items, applicationActivities: nil)
    }
    func updateUIViewController(_ uiViewController: UIActivityViewController, context: Context) {}
}

// MARK: - View

struct MediaGalleryView: View {
    let attachments: [MediaAttachment]
    @Environment(\.dismiss) private var dismiss
    @State private var selected: Set<UUID> = []
    @State private var fullScreenID: UUID?
    @State private var showShare = false
    @State private var shareItems: [Any] = []
    @State private var showComparison = false
    @State private var comparisonImage: UIImage?
    @State private var toast = ""

    private var chosen: [MediaAttachment] { attachments.filter { selected.contains($0.id) } }
    private var imageCount: Int { attachments.filter { $0.kind == .image }.count }

    var body: some View {
        NavigationStack {
            ScrollView {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 100), spacing: 8)], spacing: 8) {
                    ForEach(attachments) { att in
                        ZStack(alignment: .topTrailing) {
                            thumbnail(att)
                                .frame(height: 100)
                                .clipShape(RoundedRectangle(cornerRadius: 10))
                            if selected.contains(att.id) {
                                Image(systemName: "checkmark.circle.fill")
                                    .font(.title2).foregroundStyle(.blue)
                                    .padding(4)
                            }
                        }
                        .contentShape(Rectangle())
                        .onTapGesture { toggle(att) }
                        .contextMenu {
                            Button { fullScreenID = att.id } label: {
                                Label("放大查看", systemImage: "arrow.up.left.and.arrow.down.right")
                            }
                            Button {
                                Task {
                                    let r = await MediaExportService.saveToPhotos([att])
                                    toast = "已保存 \(r.saved) 项，失败 \(r.failed) 项"
                                }
                            } label: { Label("保存这一项", systemImage: "square.and.arrow.down") }
                        }
                    }
                }
                .padding(8)
            }
            .navigationTitle("媒体画廊（\(attachments.count)）")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) { Button("关闭") { dismiss() } }
                ToolbarItem(placement: .topBarTrailing) {
                    Button(selected.count == attachments.count ? "取消全选" : "全选") {
                        selected = selected.count == attachments.count ? [] : Set(attachments.map(\.id))
                    }
                }
            }
            .safeAreaInset(edge: .bottom) { actionBar }
            .fullScreenCover(item: $fullScreenID) { id in fullPage(id) }
            .sheet(isPresented: $showShare) { ActivityView(items: shareItems) }
            .sheet(isPresented: $showComparison) { comparisonSheet }
            .overlay(alignment: .top) {
                if !toast.isEmpty {
                    Text(toast).font(.caption).padding(.horizontal, 12).padding(.vertical, 6)
                        .background(.ultraThinMaterial, in: Capsule())
                        .padding(.top, 6)
                        .onAppear {
                            DispatchQueue.main.asyncAfter(deadline: .now() + 2) { toast = "" }
                        }
                }
            }
        }
    }

    @ViewBuilder
    private func thumbnail(_ att: MediaAttachment) -> some View {
        if att.kind == .image, let u = att.loadURL {
            AsyncImage(url: u) { phase in
                switch phase {
                case .success(let image): image.resizable().scaledToFill()
                default:
                    ZStack { Color.black.opacity(0.25); ProgressView().scaleEffect(0.6) }
                }
            }
        } else {
            ZStack {
                Color.black.opacity(0.25)
                VStack(spacing: 2) {
                    Image(systemName: att.kind.icon).font(.title2)
                    Text(att.name.isEmpty ? att.kind.label : att.name)
                        .font(.caption2).lineLimit(1).padding(.horizontal, 4)
                }
            }
        }
    }

    private func toggle(_ att: MediaAttachment) {
        if selected.contains(att.id) { selected.remove(att.id) } else { selected.insert(att.id) }
    }

    private var actionBar: some View {
        HStack(spacing: 10) {
            Button {
                Task {
                    let r = await MediaExportService.saveToPhotos(chosen)
                    toast = "已保存 \(r.saved) 项，失败 \(r.failed) 项"
                }
            } label: {
                Label("保存 \(selected.count)", systemImage: "square.and.arrow.down")
            }.disabled(chosen.isEmpty)

            Button {
                Task {
                    let items = await MediaExportService.shareItems(chosen)
                    shareItems = items
                    showShare = !items.isEmpty
                }
            } label: {
                Label("分享", systemImage: "square.and.arrow.up")
            }.disabled(chosen.isEmpty)

            Button {
                Task { await makeComparison() }
            } label: {
                Label("对比图", systemImage: "rectangle.on.rectangle")
            }.disabled(imageCount < 2)
        }
        .font(.caption)
        .buttonStyle(.borderedProminent)
        .padding(10)
        .background(.ultraThinMaterial)
    }

    private func makeComparison() async {
        var imgs: [UIImage] = []
        for att in chosen where att.kind == .image {
            guard let d = await MediaExportService.data(for: att), let img = UIImage(data: d) else { continue }
            imgs.append(img)
        }
        guard imgs.count >= 2 else { toast = "请至少选中两张图片"; return }
        comparisonImage = ImageUtils.comparisonImage(imgs)
        showComparison = comparisonImage != nil
    }

    @ViewBuilder
    private func fullPage(_ id: UUID) -> some View {
        let list = attachments
        NavigationStack {
            TabView(selection: Binding(
                get: { id },
                set: { fullScreenID = $0 }
            )) {
                ForEach(list) { att in
                    ZStack {
                        Color.black.ignoresSafeArea()
                        if att.kind == .image, let u = att.loadURL {
                            AsyncImage(url: u) { phase in
                                if case .success(let image) = phase { ZoomableImageView(image: image) }
                                else { ProgressView().tint(.white) }
                            }
                        } else {
                            MediaAttachmentView(att: att)
                        }
                    }
                    .tag(att.id)
                }
            }
            .tabViewStyle(.page(indexDisplayMode: .automatic))
            .toolbar {
                ToolbarItem(placement: .topBarLeading) { Button("完成") { fullScreenID = nil } }
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        guard let att = list.first(where: { $0.id == id }) else { return }
                        Task {
                            let r = await MediaExportService.saveToPhotos([att])
                            toast = "已保存 \(r.saved) 项，失败 \(r.failed) 项"
                        }
                    } label: { Image(systemName: "square.and.arrow.down") }
                }
            }
        }
    }

    @ViewBuilder
    private var comparisonSheet: some View {
        NavigationStack {
            ZStack {
                Color.black.ignoresSafeArea()
                if let img = comparisonImage {
                    Image(uiImage: img).resizable().scaledToFit()
                }
            }
            .toolbar {
                ToolbarItem(placement: .topBarLeading) { Button("完成") { showComparison = false } }
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        guard let img = comparisonImage else { return }
                        Task { toast = await MediaExportService.saveUIImage(img) ? "对比图已保存" : "保存失败或权限不足" }
                    } label: { Image(systemName: "square.and.arrow.down") }
                }
            }
        }
    }
}
