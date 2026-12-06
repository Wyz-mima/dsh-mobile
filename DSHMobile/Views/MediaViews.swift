import SwiftUI
import UIKit
import AVKit
import Photos

// 单个媒体附件渲染
struct MediaAttachmentView: View {
    let att: MediaAttachment
    @State private var showFull = false
    @State private var saved = false

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            switch att.kind {
            case .image:
                imageView
            case .video:
                if let u = att.loadURL {
                    VideoPlayer(player: AVPlayer(url: u)).frame(height: 240)
                        .clipShape(RoundedRectangle(cornerRadius: 12))
                        .overlay(RoundedRectangle(cornerRadius: 12).stroke(.white.opacity(0.15)))
                } else {
                    broken("视频地址无效")
                }
            case .audio:
                audioView
            case .file:
                Label(att.name.isEmpty ? att.kind.label : att.name, systemImage: att.kind.icon)
                    .padding(10).background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 10))
            }
        }
        .sheet(isPresented: $showFull) { fullScreenViewer }
    }

    @ViewBuilder
    private var imageView: some View {
        if let u = att.loadURL {
            AsyncImage(url: u) { phase in
                switch phase {
                case .empty:
                    ZStack { Rectangle().fill(.ultraThinMaterial).frame(height: 180); ProgressView() }
                case .success(let image):
                    image.resizable().scaledToFit().frame(maxHeight: 320)
                        .onTapGesture { showFull = true }
                        .contextMenu {
                            Button(action: {
                                saveImageFromURL(u)
                                saved = true
                            }) {
                                Label(saved ? "已保存" : "保存到相册", systemImage: saved ? "checkmark" : "square.and.arrow.down")
                            }
                            Button(action: {
                                UIPasteboard.general.string = u.absoluteString
                            }) {
                                Label("复制链接", systemImage: "link")
                            }
                        }
                case .failure:
                    broken("图片加载失败")
                @unknown default:
                    broken("图片加载失败")
                }
            }
        } else {
            broken("图片地址无效")
        }
    }

    private func broken(_ text: String) -> some View {
        VStack(spacing: 6) {
            Image(systemName: "exclamationmark.triangle").font(.title).foregroundStyle(.secondary)
            Text(text).font(.caption2).foregroundStyle(.secondary)
            if !att.url.isEmpty { Text(att.url).font(.caption2).foregroundStyle(.blue).lineLimit(1) }
        }.frame(maxWidth: .infinity, minHeight: 100)
    }

    private var audioView: some View {
        HStack(spacing: 12) {
            Image(systemName: "waveform").font(.title2).foregroundStyle(.blue)
            VStack(alignment: .leading, spacing: 2) {
                Text(att.name.isEmpty ? "语音" : att.name).font(.subheadline)
                Text(att.mime.isEmpty ? att.kind.label : att.mime).font(.caption2).foregroundStyle(.secondary)
            }
            Spacer()
            if let u = att.loadURL { AudioPlayerButton(url: u) }
        }
        .padding(12).background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 12))
    }

    private var fullScreenViewer: some View {
        NavigationStack {
            ZStack {
                Color.black.ignoresSafeArea()
                if let u = att.loadURL {
                    AsyncImage(url: u) { phase in
                        if case .success(let image) = phase {
                            ZoomableImageView(image: image)
                        } else { ProgressView().tint(.white) }
                    }
                }
            }
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) { Button("完成") { showFull = false } }
            }
        }
    }

    // 从 URL 异步加载真实 UIImage 再存相册（data: URI 也能存）
    private func saveImageFromURL(_ url: URL) {
        Task {
            let data: Data?
            if url.scheme?.lowercased() == "data",
               let raw = url.absoluteString.split(separator: ",").last,
               let d = Data(base64Encoded: String(raw)) { data = d }
            else { data = try? Data(contentsOf: url) }
            guard let d = data, let img = UIImage(data: d) else { return }
            let status = await PHPhotoLibrary.requestAuthorization(for: .addOnly)
            if status == .authorized || status == .limited {
                UIImageWriteToSavedPhotosAlbum(img, nil, nil, nil)
            }
        }
    }
}

// 音频播放按钮
struct AudioPlayerButton: View {
    let url: URL
    @State private var player: AVPlayer?
    @State private var playing = false
    var body: some View {
        Button {
            if playing { player?.pause(); playing = false }
            else {
                if player == nil { player = AVPlayer(url: url) }
                player?.play(); playing = true
            }
        } label: {
            Image(systemName: playing ? "pause.circle.fill" : "play.circle.fill")
                .font(.title).foregroundStyle(.blue)
        }
        .onDisappear { player?.pause() }
    }
}

// 可缩放大图（接收 SwiftUI.Image，避免 UIImage 类型不匹配）
struct ZoomableImageView: View {
    let image: Image
    @State private var scale: CGFloat = 1
    @State private var offset: CGSize = .zero
    var body: some View {
        image.resizable().scaledToFit()
            .scaleEffect(scale).offset(offset)
            .gesture(
                MagnificationGesture().onChanged { scale = $0 }
                    .onEnded { _ in scale = min(max(scale, 1), 5) }
            )
            .gesture(
                DragGesture().onChanged { offset = $0.translation }
                    .onEnded { _ in if scale <= 1 { offset = .zero } }
            )
    }
}
