import SwiftUI
import UIKit
import PhotosUI

struct BarcodeStudioView: View {
    // 所有 State 都有默认值，保证无参构造可用
    @State private var inputText = "https://example.com"
    @State private var selectedType: BarcodeType = .qr
    @State private var foregroundColor: Color = .black
    @State private var backgroundColor: Color = .white
    @State private var scale: Double = 8
    @State private var generatedImage: UIImage?
    @State private var history: [BarcodeHistoryItem] = []
    @State private var pickerItem: PhotosPickerItem?
    @State private var scanResult = ""
    @State private var showingAlert = false
    @State private var alertMessage = ""

    private let core = BarcodeStudioCore.shared

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 20) {
                    inputSection
                    styleSection
                    previewSection
                    actionSection
                    if !scanResult.isEmpty {
                        decodeSection
                    }
                    historySection
                }
                .padding()
            }
            .navigationTitle("条码工坊")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        core.clearHistory()
                        history = []
                    } label: {
                        Image(systemName: "trash")
                    }
                    .disabled(history.isEmpty)
                }
            }
            .onAppear {
                history = core.loadHistory()
            }
            .alert("提示", isPresented: $showingAlert) {
                Button("知道了", role: .cancel) { }
            } message: {
                Text(alertMessage)
            }
            .onChange(of: pickerItem) { _, newItem in
                handlePickerChange(newItem)
            }
        }
    }

    // MARK: - 内容设置
    private var inputSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            Label("内容设置", systemImage: "textformat")
                .font(.headline)

            TextField("输入文本或链接", text: $inputText)
                .textFieldStyle(.roundedBorder)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()

            Picker("条码类型", selection: $selectedType) {
                ForEach(BarcodeType.allCases) { type in
                    Text(type.displayName).tag(type)
                }
            }
            .pickerStyle(.segmented)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding()
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 16))
    }

    // MARK: - 样式调整
    private var styleSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            Label("样式调整", systemImage: "paintbrush")
                .font(.headline)

            HStack {
                ColorPicker("前景色", selection: $foregroundColor)
                ColorPicker("背景色", selection: $backgroundColor)
            }

            VStack(alignment: .leading, spacing: 4) {
                HStack {
                    Text("缩放")
                    Spacer()
                    Text("\(Int(scale))×")
                        .foregroundStyle(.secondary)
                }
                Slider(value: $scale, in: 2...16, step: 1)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding()
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 16))
    }

    // MARK: - 预览
    private var previewSection: some View {
        VStack(spacing: 12) {
            Label("实时预览", systemImage: "eye")
                .font(.headline)
                .frame(maxWidth: .infinity, alignment: .leading)

            ZStack {
                RoundedRectangle(cornerRadius: 16)
                    .fill(Color(.secondarySystemBackground))

                if let image = generatedImage {
                    Image(uiImage: image)
                        .resizable()
                        .scaledToFit()
                        .padding(16)
                } else {
                    VStack(spacing: 8) {
                        Image(systemName: "barcode")
                            .font(.system(size: 40))
                            .foregroundStyle(.secondary)
                        Text("点击“生成条码”开始")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                }
            }
            .frame(height: 260)
            .clipShape(RoundedRectangle(cornerRadius: 16))
            .overlay {
                RoundedRectangle(cornerRadius: 16)
                    .stroke(.quaternary, lineWidth: 1)
            }
        }
        .padding()
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 16))
    }

    // MARK: - 操作区
    private var actionSection: some View {
        VStack(spacing: 12) {
            Button(action: generate) {
                Label("生成条码", systemImage: "wand.and.stars")
                    .frame(maxWidth: .infinity)
                    .padding()
                    .background(Color.accentColor)
                    .foregroundColor(.white)
                    .clipShape(RoundedRectangle(cornerRadius: 12))
            }

            HStack(spacing: 12) {
                Button(action: copyText) {
                    Label("复制文本", systemImage: "doc.on.doc")
                        .frame(maxWidth: .infinity)
                        .padding()
                        .background(Color(.tertiarySystemFill))
                        .clipShape(RoundedRectangle(cornerRadius: 12))
                }

                PhotosPicker(selection: $pickerItem, matching: .images) {
                    Label("扫码解码", systemImage: "photo")
                        .frame(maxWidth: .infinity)
                        .padding()
                        .background(Color(.tertiarySystemFill))
                        .clipShape(RoundedRectangle(cornerRadius: 12))
                }
            }

            if let image = generatedImage {
                ShareLink(
                    item: image.pngData() ?? Data(),
                    preview: SharePreview("条码图片", image: Image(uiImage: image))
                ) {
                    Label("分享图片", systemImage: "square.and.arrow.up")
                        .frame(maxWidth: .infinity)
                        .padding()
                        .background(Color(.tertiarySystemFill))
                        .clipShape(RoundedRectangle(cornerRadius: 12))
                }
            }
        }
    }

    // MARK: - 识别结果
    private var decodeSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            Label("识别结果", systemImage: "text.viewfinder")
                .font(.headline)

            Text(scanResult)
                .font(.body)
                .textSelection(.enabled)

            Button("用识别结果生成") {
                inputText = scanResult
                generate()
            }
            .font(.subheadline)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding()
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 16))
    }

    // MARK: - 历史记录
    private var historySection: some View {
        VStack(alignment: .leading, spacing: 12) {
            Label("生成历史", systemImage: "clock.arrow.circlepath")
                .font(.headline)

            if history.isEmpty {
                Text("暂无历史记录")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            } else {
                ForEach(history) { item in
                    Button {
                        inputText = item.text
                        selectedType = item.type
                        generate()
                    } label: {
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(item.text)
                                    .lineLimit(1)
                                    .font(.subheadline)
                                Text("\(item.type.shortName) · \(core.formattedDate(item.createdAt))")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                            Spacer()
                            Image(systemName: "chevron.right")
                                .font(.caption)
                                .foregroundStyle(.tertiary)
                        }
                        .padding(.vertical, 4)
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding()
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 16))
    }

    // MARK: - 行为
    private func generate() {
        guard !inputText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            alertMessage = "请先输入要编码的文本或链接"
            showingAlert = true
            return
        }

        let image = core.generateImage(
            text: inputText,
            type: selectedType,
            foreground: UIColor(foregroundColor),
            background: UIColor(backgroundColor),
            scale: CGFloat(scale)
        )

        if let image {
            withAnimation(.spring()) {
                generatedImage = image
            }
            history = core.recordHistory(text: inputText, type: selectedType)
        } else {
            alertMessage = "生成失败，请尝试更换内容或参数"
            showingAlert = true
        }
    }

    private func copyText() {
        let trimmed = inputText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            alertMessage = "没有可复制的文本"
            showingAlert = true
            return
        }
        UIPasteboard.general.string = trimmed
        alertMessage = "文本已复制到剪贴板"
        showingAlert = true
    }

    private func handlePickerChange(_ item: PhotosPickerItem?) {
        guard let item else { return }
        Task {
            do {
                // loadTransferable 返回 Data?，需解包
                guard let data = try await item.loadTransferable(type: Data.self),
                      let image = UIImage(data: data) else {
                    await MainActor.run {
                        alertMessage = "无法读取所选图片"
                        showingAlert = true
                    }
                    return
                }
                let text = core.decodeText(from: image)
                await MainActor.run {
                    if let text, !text.isEmpty {
                        scanResult = text
                        inputText = text
                    } else {
                        alertMessage = "未识别到二维码，请换一张图片试试"
                        showingAlert = true
                    }
                }
            } catch {
                await MainActor.run {
                    alertMessage = "读取图片失败：\(error.localizedDescription)"
                    showingAlert = true
                }
            }
        }
    }
}
