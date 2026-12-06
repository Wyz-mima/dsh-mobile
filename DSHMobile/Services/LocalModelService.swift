import Foundation

// 本地大模型文件管理：把用户选的模型文件复制进 App 沙盒 Documents/Models，
// 并提供删除/列表/大小查询。真正推理交给用户自己的运行时（本服务只存文件+配置）。
struct LocalModelService {

    static let shared = LocalModelService()

    private var modelsDir: URL {
        let d = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        let dir = d.appendingPathComponent("Models", isDirectory: true)
        if !FileManager.default.fileExists(atPath: dir.path) {
            try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        }
        return dir
    }

    // 从"文件"App 选中的 URL 复制一份进沙盒，返回 (文件名, 大小, 错误)
    func importFile(from url: URL) -> (fileName: String, size: Int64, error: String?) {
        let accessed = url.startAccessingSecurityScopedResource()
        defer { if accessed { url.stopAccessingSecurityScopedResource() } }
        let name = url.lastPathComponent
        let dest = modelsDir.appendingPathComponent(name)
        // 同名则加时间戳后缀，避免覆盖
        let finalDest: URL
        if FileManager.default.fileExists(atPath: dest.path) {
            let ts = Int(Date().timeIntervalSince1970)
            let e = (name as NSString).pathExtension
            let base = (name as NSString).deletingPathExtension
            finalDest = modelsDir.appendingPathComponent(e.isEmpty ? "\(base)_\(ts)" : "\(base)_\(ts).\(e)")
        } else {
            finalDest = dest
        }
        do {
            if FileManager.default.fileExists(atPath: finalDest.path) {
                try FileManager.default.removeItem(at: finalDest)
            }
            try FileManager.default.copyItem(at: url, to: finalDest)
            let size = (try? FileManager.default.attributesOfItem(atPath: finalDest.path)[.size] as? Int64) ?? 0
            return (finalDest.lastPathComponent, size, nil)
        } catch {
            return ("", 0, "导入失败：\(error.localizedDescription)")
        }
    }

    func fileURL(for fileName: String) -> URL? {
        let u = modelsDir.appendingPathComponent(fileName)
        return FileManager.default.fileExists(atPath: u.path) ? u : nil
    }

    func delete(fileName: String) {
        guard let u = fileURL(for: fileName) else { return }
        try? FileManager.default.removeItem(at: u)
    }

    // 已占用空间
    func totalSize() -> Int64 {
        guard let files = try? FileManager.default.contentsOfDirectory(at: modelsDir, includingPropertiesForKeys: [.fileSizeKey]) else { return 0 }
        return files.reduce(0) { sum, u in
            let s = (try? u.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
            return sum + Int64(s)
        }
    }
}
