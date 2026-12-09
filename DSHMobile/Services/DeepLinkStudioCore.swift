import Foundation
import Combine
import SwiftUI
import UIKit
import CoreImage

// MARK: - 数据模型

/// 深链查询参数：一个查询键及其默认值（示例值）
struct DeepLinkStudioParameter: Codable, Hashable, Identifiable {
    var id: UUID = UUID()
    var key: String = ""
    var defaultValue: String = ""
}

/// 深链模板：scheme + host + path + 若干查询参数
struct DeepLinkStudioTemplate: Codable, Hashable, Identifiable {
    var id: UUID = UUID()
    var name: String = "新模板"
    var scheme: String = "dshmobile"
    var host: String = ""
    var path: String = ""
    var parameters: [DeepLinkStudioParameter] = []
    var createdAt: Date = Date()
}

/// 查询项解析结果
struct DeepLinkStudioQueryItem: Identifiable, Hashable {
    var id: UUID = UUID()
    var name: String = ""
    var value: String = ""
}

/// URL 解析结果（按 scheme / host / path / query 分项展示）
struct DeepLinkStudioParseResult: Identifiable, Hashable {
    var id: UUID = UUID()
    var scheme: String = ""
    var host: String = ""
    var path: String = ""
    var fragment: String = ""
    var queryItems: [DeepLinkStudioQueryItem] = []
    var raw: String = ""
}

// MARK: - 状态与业务逻辑

/// 深链管理器核心状态：模板管理、参数填充、链接生成与解析、复制、测试唤起、二维码
final class DeepLinkStudioCore: ObservableObject {

    @Published var templates: [DeepLinkStudioTemplate] = []
    @Published var selectedTemplateID: UUID?
    @Published var parameterValues: [String: String] = [:]
    @Published var generatedURL: String = ""
    @Published var parseResult: DeepLinkStudioParseResult?
    @Published var qrImage: UIImage?
    @Published var message: String = ""
    @Published var showMessage: Bool = false

    private let storageKey = "DeepLinkStudio.templates.v1"

    init() {
        loadTemplates()
    }

    /// 当前选中的模板
    var selectedTemplate: DeepLinkStudioTemplate? {
        templates.first { $0.id == selectedTemplateID }
    }

    // MARK: 本地持久化

    /// 从 UserDefaults 读取模板，首次使用时写入示例模板
    func loadTemplates() {
        guard let data = UserDefaults.standard.data(forKey: storageKey),
              let decoded = try? JSONDecoder().decode([DeepLinkStudioTemplate].self, from: data) else {
            templates = [makeSampleTemplate()]
            selectedTemplateID = templates.first?.id
            syncParameterValues()
            return
        }
        templates = decoded
        if selectedTemplateID == nil || !templates.contains(where: { $0.id == selectedTemplateID }) {
            selectedTemplateID = templates.first?.id
        }
        syncParameterValues()
    }

    /// 将模板保存到 UserDefaults
    func saveTemplates() {
        guard let data = try? JSONEncoder().encode(templates) else { return }
        UserDefaults.standard.set(data, forKey: storageKey)
    }

    /// 生成一个示例模板 dshmobile://chat?id=123
    private func makeSampleTemplate() -> DeepLinkStudioTemplate {
        var template = DeepLinkStudioTemplate()
        template.name = "聊天页示例"
        template.scheme = "dshmobile"
        template.host = "chat"
        template.path = ""
        var parameter = DeepLinkStudioParameter()
        parameter.key = "id"
        parameter.defaultValue = "123"
        template.parameters = [parameter]
        return template
    }

    // MARK: 模板管理

    /// 选中模板并同步参数默认值
    func selectTemplate(id: UUID) {
        selectedTemplateID = id
        generatedURL = ""
        parseResult = nil
        qrImage = nil
        syncParameterValues()
    }

    /// 新增模板
    func addTemplate(_ template: DeepLinkStudioTemplate) {
        templates.append(template)
        selectedTemplateID = template.id
        saveTemplates()
        resetGeneratedContent()
        syncParameterValues()
    }

    /// 更新模板
    func updateTemplate(_ template: DeepLinkStudioTemplate) {
        guard let index = templates.firstIndex(where: { $0.id == template.id }) else { return }
        templates[index] = template
        saveTemplates()
        if selectedTemplateID == template.id {
            resetGeneratedContent()
        }
        syncParameterValues()
    }

    /// 删除模板
    func deleteTemplate(id: UUID) {
        templates.removeAll { $0.id == id }
        if selectedTemplateID == id {
            selectedTemplateID = templates.first?.id
            resetGeneratedContent()
        }
        saveTemplates()
        syncParameterValues()
    }

    /// 清空生成结果
    private func resetGeneratedContent() {
        generatedURL = ""
        parseResult = nil
        qrImage = nil
    }

    /// 按当前模板的参数默认值同步填充值（保留已填写内容）
    func syncParameterValues() {
        guard let template = selectedTemplate else {
            parameterValues = [:]
            return
        }
        var values: [String: String] = [:]
        for parameter in template.parameters {
            let key = parameter.id.uuidString
            values[key] = parameterValues[key] ?? parameter.defaultValue
        }
        parameterValues = values
    }

    // MARK: 生成与解析

    /// 根据选中模板与填充参数生成完整 URL，并生成二维码
    func generateURL() {
        guard let template = selectedTemplate else {
            notify("请先添加或选择一个深链模板")
            return
        }
        let scheme = template.scheme.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !scheme.isEmpty else {
            notify("Scheme 不能为空")
            return
        }

        var components = URLComponents()
        components.scheme = scheme
        let host = template.host.trimmingCharacters(in: .whitespacesAndNewlines)
        components.host = host.isEmpty ? nil : host

        var path = template.path.trimmingCharacters(in: .whitespacesAndNewlines)
        if !path.isEmpty && !path.hasPrefix("/") {
            path = "/" + path
        }
        components.path = path

        var queryItems: [URLQueryItem] = []
        for parameter in template.parameters {
            let key = parameter.key.trimmingCharacters(in: .whitespacesAndNewlines)
            if key.isEmpty { continue }
            let value = parameterValues[parameter.id.uuidString] ?? parameter.defaultValue
            queryItems.append(URLQueryItem(name: key, value: value))
        }
        components.queryItems = queryItems.isEmpty ? nil : queryItems

        guard let urlString = components.string, let parsed = parseURL(urlString) else {
            notify("生成失败，请检查 Scheme 或参数格式")
            return
        }

        generatedURL = urlString
        parseResult = parsed
        qrImage = makeQRCode(from: urlString)
        notify("已生成深链")
    }

    /// 解析 URL 字符串为分项结果
    func parseURL(_ string: String) -> DeepLinkStudioParseResult? {
        guard let components = URLComponents(string: string), components.scheme != nil else {
            return nil
        }
        let items = (components.queryItems ?? []).map { item in
            DeepLinkStudioQueryItem(id: UUID(), name: item.name, value: item.value ?? "")
        }
        return DeepLinkStudioParseResult(
            id: UUID(),
            scheme: components.scheme ?? "",
            host: components.host ?? "",
            path: components.path,
            fragment: components.fragment ?? "",
            queryItems: items,
            raw: string
        )
    }

    // MARK: 交互动作

    /// 复制生成的深链到剪贴板
    func copyToClipboard() {
        guard !generatedURL.isEmpty else {
            notify("请先生成深链")
            return
        }
        UIPasteboard.general.string = generatedURL
        notify("已复制到剪贴板")
    }

    /// 在主线程测试唤起目标应用，无效时优雅提示
    func testOpen() {
        guard !generatedURL.isEmpty else {
            notify("请先生成深链")
            return
        }
        guard let url = URL(string: generatedURL) else {
            notify("链接格式无效，无法打开")
            return
        }
        DispatchQueue.main.async {
            if UIApplication.shared.canOpenURL(url) {
                UIApplication.shared.open(url, options: [:]) { [weak self] success in
                    DispatchQueue.main.async {
                        self?.notify(success ? "已唤起目标应用" : "系统未能打开该链接")
                    }
                }
            } else {
                self.notify("无法唤起：请确认目标 App 已安装，并在 Info.plist 的 LSApplicationQueriesSchemes 中登记该 Scheme")
            }
        }
    }

    /// 弹出提示
    private func notify(_ text: String) {
        message = text
        showMessage = true
    }

    // MARK: 二维码

    /// 使用 CoreImage 的 CIQRCodeGenerator 自绘二维码，避免第三方库
    private func makeQRCode(from string: String) -> UIImage? {
        guard let data = string.data(using: .utf8),
              let filter = CIFilter(name: "CIQRCodeGenerator") else {
            return nil
        }
        filter.setValue(data, forKey: "inputMessage")
        filter.setValue("M", forKey: "inputCorrectionLevel")
        guard let outputImage = filter.outputImage else { return nil }

        let scale: CGFloat = 10
        let scaled = outputImage.transformed(by: CGAffineTransform(scaleX: scale, y: scale))
        let context = CIContext()
        guard let cgImage = context.createCGImage(scaled, from: scaled.extent) else { return nil }
        return UIImage(cgImage: cgImage)
    }
}
