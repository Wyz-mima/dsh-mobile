import SwiftUI
import UIKit
import AVFoundation

// MARK: - 相机权限
/// 权限按需申请：点拍照按钮时才查/请求，不在启动时一把梭。
enum CameraPermission {
    enum Status {
        case authorized
        case notDetermined
        case denied      // 被拒绝或受限（含家长控制）
    }

    static var status: Status {
        let s = AVCaptureDevice.authorizationStatus(for: .video)
        if s == .authorized { return .authorized }
        if s == .notDetermined { return .notDetermined }
        return .denied
    }

    /// 请求相机权限。completion 不在主线程，调用方需切回主线程再改 UI。
    static func request() async -> Bool {
        await withCheckedContinuation { continuation in
            AVCaptureDevice.requestAccess(for: .video) { granted in
                continuation.resume(returning: granted)
            }
        }
    }
}

// MARK: - UIImagePickerController 包装
/// UIViewControllerRepresentable 包装系统相机，拍照完成后回调 UIImage。
/// 前提：Info.plist 必须含 NSCameraUsageDescription，否则首次打开相机直接崩溃。
struct CameraCaptureView: UIViewControllerRepresentable {
    var onCapture: (UIImage) -> Void
    var onCancel: (() -> Void)?
    var onError: ((String) -> Void)?

    @Environment(\.dismiss) private var dismiss

    init(onCapture: @escaping (UIImage) -> Void,
         onCancel: (() -> Void)? = nil,
         onError: ((String) -> Void)? = nil) {
        self.onCapture = onCapture
        self.onCancel = onCancel
        self.onError = onError
    }

    func makeUIViewController(context: Context) -> UIImagePickerController {
        let picker = UIImagePickerController()
        picker.sourceType = .camera
        picker.cameraCaptureMode = .photo
        picker.allowsEditing = false
        picker.delegate = context.coordinator
        picker.modalPresentationStyle = .fullScreen
        return picker
    }

    func updateUIViewController(_ uiViewController: UIImagePickerController, context: Context) {}

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    final class Coordinator: NSObject, UIImagePickerControllerDelegate, UINavigationControllerDelegate {
        private let parent: CameraCaptureView

        init(_ parent: CameraCaptureView) { self.parent = parent }

        func imagePickerController(
            _ picker: UIImagePickerController,
            didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey: Any]
        ) {
            // .originalImage 系统已按 EXIF 方向修正，不要再手动旋转
            let image = info[.originalImage] as? UIImage
            parent.dismiss()                       // 先关相机再处理图片，降低内存峰值
            if let image {
                parent.onCapture(image)
            } else {
                parent.onError?("拍摄失败：未获取到照片")
            }
        }

        func imagePickerControllerDidCancel(_ picker: UIImagePickerController) {
            parent.dismiss()
            parent.onCancel?()
        }
    }
}

// MARK: - 带权限处理的拍照按钮
/// 直接放进 ContentView 输入区 HStack：自动判断设备支持、按需申请权限、被拒后引导去设置。
struct CameraCaptureButton: View {
    var onCapture: (UIImage) -> Void
    var onError: ((String) -> Void)?

    @State private var showPicker = false
    @State private var showSettingsAlert = false

    init(onCapture: @escaping (UIImage) -> Void,
         onError: ((String) -> Void)? = nil) {
        self.onCapture = onCapture
        self.onError = onError
    }

    var body: some View {
        Button { openCamera() } label: {
            Image(systemName: "camera.circle.fill")
                .font(.system(size: 28))
                .foregroundStyle(.orange)
        }
        .fullScreenCover(isPresented: $showPicker) {
            CameraCaptureView { image in
                showPicker = false
                onCapture(image)
            } onCancel: {
                showPicker = false
            } onError: { message in
                showPicker = false
                onError?(message)
            }
        }
        .alert("无法使用相机", isPresented: $showSettingsAlert) {
            Button("去设置") {
                guard let url = URL(string: UIApplication.openSettingsURLString) else { return }
                UIApplication.shared.open(url, options: [:], completionHandler: nil)
            }
            Button("取消", role: .cancel) {}
        } message: {
            Text("请在系统设置中允许使用相机后重试。")
        }
    }

    private func openCamera() {
        guard UIImagePickerController.isSourceTypeAvailable(.camera) else {
            onError?("当前设备没有可用相机（模拟器不支持拍照）")
            return
        }
        switch CameraPermission.status {
        case .authorized:
            showPicker = true
        case .notDetermined:
            Task { @MainActor in
                let granted = await CameraPermission.request()
                if granted {
                    showPicker = true
                } else {
                    onError?("相机权限被拒绝，无法拍照")
                }
            }
        case .denied:
            showSettingsAlert = true
        }
    }
}
