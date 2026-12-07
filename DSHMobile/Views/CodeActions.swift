import Foundation
import SwiftUI
import UIKit
import UniformTypeIdentifiers

// MARK: - 代码动作：复制到剪贴板 / 存为文件 / 系统分享
// 零业务依赖，只使用系统框架；供代码块、片段库、Diff 视图复用。
// 建议放置：DSHMobile/Services/CodeActions.swift

enum CodeFileAction {

    /// 语言标识 → 常用文件扩展名（决定导出文件类型与 Xcode 高亮）
    static func fileExtension(for language: String) -> String {
        switch language.lowercased() {
        case "swift": return "swift"
        case "python", "py": return "py"
        case "javascript", "js", "jsx", "node": return "js"
        case "typescript", "ts", "tsx": return "ts"
        case "json": return "json"
        case "html": return "html"
        case "css", "scss", "sass": return language.lowercased()
        case "sql": return "sql"
        case "bash", "sh", "shell", "zsh": return "sh"
        case "c", "cpp", "c++", "cc", "h", "hpp":
            return language.lowercased() == "c++" ? "cpp" : language.lowercased()
        case "java": return "java"
        case "kotlin", "kt": return "kt"
        case "go": return "go"
        case "rust", "rs": return "rs"
        case "php": return "php"
        case "ruby", "rb": return "rb"
        case "markdown", "md": return "md"
        case "yaml", "yml": return "yaml"
        case "xml": return "xml"
        case "diff", "patch": return "diff"
        case "dockerfile": return "txt"
        default: return "txt"
        }
    }

    static func contentType(for language: String) -> UTType {
        UTType(filenameExtension: fileExtension(for: language)) ?? .plainText
    }

    /// 写入 App 沙盒临时目录，返回可被 UIActivityViewController / UIDocumentPicker 消费的 URL
    @discardableResult
    static func writeTemporaryFile(_ code: String, language: String) -> URL? {
        let ext = fileExtension(for: language)
        let name = "DSH_Code_\(UUID().uuidString.prefix(8)).\(ext)"
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(name)
        do {
            try code.write(to: url, atomically: true, encoding: .utf8)
            return url
        } catch {
            return nil
        }
    }

    static func copyToPasteboard(_ code: String) {
        UIPasteboard.general.string = code
    }
}

// MARK: - UIKit 转场包装（Identifiable 包装避免 [Any] 无法用于 sheet(item:)）

struct CodeSharePayload: Identifiable {
    let id = UUID()
    let items: [Any]
}

struct CodeExportPayload: Identifiable {
    let id = UUID()
    let url: URL
}

/// 系统分享面板：可分享纯文本或文件 URL
struct CodeShareSheet: UIViewControllerRepresentable {
    let items: [Any]

    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: items, applicationActivities: nil)
    }

    func updateUIViewController(_ uiViewController: UIActivityViewController, context: Context) {}
}

/// 系统文件选择器（导出模式）：把临时文件保存到「文件」App / iCloud
struct CodeFileExportSheet: UIViewControllerRepresentable {
    let fileURL: URL

    func makeUIViewController(context: Context) -> UIDocumentPickerViewController {
        UIDocumentPickerViewController(forExporting: [fileURL], asCopy: true)
    }

    func updateUIViewController(_ uiViewController: UIDocumentPickerViewController, context: Context) {}
}

// MARK: - 通用动作菜单

/// 可嵌入任意代码视图的「…」菜单：复制 / 存为文件 / 分享 / 收藏 / 沙盒运行
/// 收藏与运行通过闭包回调，避免与具体 View 耦合；不传则不显示对应条目。
struct CodeActionMenu: View {
    let code: String
    let language: String
    var onFavorite: ((String, String) -> Void)? = nil   // (code, language)
    var onRun: ((String, String) -> Void)? = nil        // (code, language)

    @State private var sharePayload: CodeSharePayload? = nil
    @State private var exportPayload: CodeExportPayload? = nil

    var body: some View {
        Menu {
            Button {
                CodeFileAction.copyToPasteboard(code)
            } label: {
                Label("复制到剪贴板", systemImage: "doc.on.doc")
            }
            Button {
                if let url = CodeFileAction.writeTemporaryFile(code, language: language) {
                    exportPayload = CodeExportPayload(url: url)
                }
            } label: {
                Label("存为文件", systemImage: "square.and.arrow.down")
            }
            Button {
                sharePayload = CodeSharePayload(items: [code])
            } label: {
                Label("分享文本", systemImage: "square.and.arrow.up")
            }
            if let onFavorite {
                Button {
                    onFavorite(code, language)
                } label: {
                    Label("收藏到片段库", systemImage: "bookmark")
                }
            }
            if let onRun {
                Button {
                    onRun(code, language)
                } label: {
                    Label("在沙盒运行", systemImage: "play.circle")
                }
            }
        } label: {
            Image(systemName: "ellipsis.circle")
                .font(.caption2)
        }
        .buttonStyle(.plain)
        .sheet(item: $sharePayload) { payload in
            CodeShareSheet(items: payload.items)
        }
        .sheet(item: $exportPayload) { payload in
            CodeFileExportSheet(fileURL: payload.url)
        }
    }
}
