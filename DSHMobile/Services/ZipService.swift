import Foundation
import Compression

// 轻量 ZIP 读取：支持 stored(0) 与 deflate(8)，用于导入插件压缩包
struct ZipEntry {
    let name: String
    let data: Data
}

enum ZipService {
    static func entries(from d: Data) -> [ZipEntry] {
        // 找 EOCD（中央目录结束记录）
        var eocd = -1
        let floor = max(0, d.count - 65557)
        if d.count >= 4 {
            for i in stride(from: d.count - 4, through: floor, by: -1) {
                if u32(d, i) == 0x06054b50 { eocd = i; break }
            }
        }
        guard eocd >= 0, eocd + 20 <= d.count else { return [] }

        let count = Int(u16(d, eocd + 10))
        var cd = Int(u32(d, eocd + 16))
        var out: [ZipEntry] = []

        for _ in 0..<count {
            guard cd >= 0, cd + 46 <= d.count, u32(d, cd) == 0x02014b50 else { break }
            let method = Int(u16(d, cd + 10))
            let compSize = Int(u32(d, cd + 20))
            let uncompSize = Int(u32(d, cd + 24))
            let nameLen = Int(u16(d, cd + 28))
            let extraLen = Int(u16(d, cd + 30))
            let commentLen = Int(u16(d, cd + 32))
            let localOff = Int(u32(d, cd + 42))
            guard cd + 46 + nameLen <= d.count else { break }
            let name = String(data: d.subdata(in: (cd + 46)..<(cd + 46 + nameLen)), encoding: .utf8) ?? ""
            cd += 46 + nameLen + extraLen + commentLen

            guard localOff >= 0, localOff + 30 <= d.count, u32(d, localOff) == 0x04034b50 else { continue }
            let lName = Int(u16(d, localOff + 26))
            let lExtra = Int(u16(d, localOff + 28))
            let start = localOff + 30 + lName + lExtra
            guard start >= 0, compSize >= 0, start + compSize <= d.count else { continue }
            let raw = d.subdata(in: start..<(start + compSize))

            let content: Data?
            if method == 0 {
                content = raw
            } else if method == 8 {
                content = inflate(raw, expected: uncompSize > 0 ? uncompSize : compSize * 4 + 1024)
            } else {
                content = nil
            }
            if let c = content, !name.isEmpty, !name.hasSuffix("/") {
                out.append(ZipEntry(name: name, data: c))
            }
        }
        return out
    }

    // 从 zip 内容解析插件：优先 manifest.json，其次按 .py/.js 文件
    static func parsePlugins(from d: Data) -> [Plugin] {
        let entries = entries(from: d)
        var result: [Plugin] = []

        // manifest.json（数组或 {"plugins":[...]}）
        var manifestItems: [[String: Any]]? = nil
        if let mf = entries.first(where: { ($0.name as NSString).lastPathComponent == "manifest.json" }),
           let obj = try? JSONSerialization.jsonObject(with: mf.data) {
            if let direct = obj as? [[String: Any]] {
                manifestItems = direct
            } else if let dict = obj as? [String: Any], let nested = dict["plugins"] as? [[String: Any]] {
                manifestItems = nested
            }
        }
        if let arr = manifestItems {
            for item in arr {
                guard let name = item["name"] as? String, !name.isEmpty else { continue }
                let desc = item["desc"] as? String ?? ""
                let lang = (item["language"] as? String ?? "python").lowercased()
                var code = item["code"] as? String ?? ""
                if code.isEmpty, let file = item["file"] as? String,
                   let e = entries.first(where: { ($0.name as NSString).lastPathComponent == file }) {
                    code = String(data: e.data, encoding: .utf8) ?? ""
                }
                guard !code.isEmpty else { continue }
                let params = item["parameters"] as? [String: Any] ?? ["type": "object", "properties": [:]]
                result.append(Plugin(name: name, desc: desc, code: code, language: lang, parameters: params))
            }
        }

        // 兜底：每个 .py / .js 文件当作一个插件
        if result.isEmpty {
            for e in entries {
                let ext = (e.name as NSString).pathExtension.lowercased()
                guard ext == "py" || ext == "js",
                      let code = String(data: e.data, encoding: .utf8), !code.isEmpty else { continue }
                let base = (e.name as NSString).lastPathComponent
                let name = (base as NSString).deletingPathExtension
                result.append(Plugin(name: name, desc: "ZIP 导入：\(base)", code: code, language: ext == "py" ? "python" : "js"))
            }
        }
        return result
    }

    private static func inflate(_ raw: Data, expected: Int) -> Data? {
        let size = max(expected, 1)
        var output = [UInt8](repeating: 0, count: size)
        let written = output.withUnsafeMutableBytes { ob -> Int in
            raw.withUnsafeBytes { ib -> Int in
                guard let src = ib.baseAddress, let dst = ob.baseAddress else { return 0 }
                return compression_decode_buffer(dst, ob.count, src, ib.count, nil, COMPRESSION_ZLIB)
            }
        }
        guard written > 0 else { return nil }
        return Data(output[0..<min(written, output.count)])
    }

    private static func u16(_ d: Data, _ o: Int) -> UInt16 {
        guard o >= 0, o + 2 <= d.count else { return 0 }
        return UInt16(d[o]) | (UInt16(d[o + 1]) << 8)
    }
    private static func u32(_ d: Data, _ o: Int) -> UInt32 {
        guard o >= 0, o + 4 <= d.count else { return 0 }
        return UInt32(d[o]) | (UInt32(d[o + 1]) << 8) | (UInt32(d[o + 2]) << 16) | (UInt32(d[o + 3]) << 24)
    }
}
