import Foundation
import SwiftUI

// SwiftUISnippetGenCore.swift — 模块前缀 SGen; 仅 SwiftUI + Foundation; iOS 17+ / Swift 5.9
// 职责: 组件配置模型 / 代码生成器 / 内置模板 / 片段库持久化 Store

// MARK: - 组件类型 (14 种)

enum SGenComponentKind: String, CaseIterable, Identifiable, Codable, Hashable {
    case text = "Text", button = "Button", image = "Image", vstack = "VStack"
    case hstack = "HStack", list = "List", navigationStack = "NavigationStack"
    case toggle = "Toggle", slider = "Slider", stepper = "Stepper", label = "Label"
    case spacer = "Spacer", divider = "Divider", progressView = "ProgressView"

    var id: String { rawValue }

    var icon: String {
        switch self {
        case .text: return "textformat"
        case .button: return "capsule"
        case .image: return "photo"
        case .vstack: return "rectangle.split.3x1"
        case .hstack: return "rectangle.split.1x3"
        case .list: return "list.bullet"
        case .navigationStack: return "rectangle.topthird.inset.filled"
        case .toggle: return "switch.2"
        case .slider: return "slider.horizontal.3"
        case .stepper: return "plusminus"
        case .label: return "tag"
        case .spacer: return "arrow.left.and.right"
        case .divider: return "minus"
        case .progressView: return "progress.indicator"
        }
    }

    var usesText: Bool {
        switch self { case .text, .button, .label, .progressView: return true; default: return false }
    }
    var usesImage: Bool { self == .image || self == .label }
    var usesStack: Bool { self == .vstack || self == .hstack }
}

// MARK: - 属性枚举

enum SGenFont: String, CaseIterable, Codable, Hashable {
    case largeTitle, title, title2, title3, headline, body, callout, subheadline, footnote, caption
    var code: String { ".\(rawValue)" }
}

enum SGenColorOption: String, CaseIterable, Codable, Hashable {
    case primary, secondary, red, orange, yellow, green, blue, purple, pink, gray, white, black
    var code: String { ".\(rawValue)" }
}

enum SGenAlignment: String, CaseIterable, Codable, Hashable {
    case leading, center, trailing
    var code: String { ".\(rawValue)" }
}

// MARK: - 组件配置模型

struct SGenComponentConfig: Identifiable, Codable, Hashable {
    var id: UUID = UUID()
    var kind: SGenComponentKind = .text
    var text: String = "Hello, SwiftUI!"
    var systemImage: String = "star.fill"
    var font: SGenFont = .body
    var color: SGenColorOption = .primary
    var padding: Double = 16
    var cornerRadius: Double = 12
    var useBackground: Bool = false
    var backgroundColor: SGenColorOption = .blue
    var alignment: SGenAlignment = .center
    var spacing: Double = 8
    var toggleOn: Bool = true
    var sliderValue: Double = 0.5
    var stepperValue: Int = 0
}

// MARK: - 代码生成器

enum SGenCodeGenerator {

    /// 转义 Swift 字符串字面量
    static func escape(_ s: String) -> String {
        var out = s.replacingOccurrences(of: "\\", with: "\\\\")
        out = out.replacingOccurrences(of: "\"", with: "\\\"")
        out = out.replacingOccurrences(of: "\n", with: "\\n")
        out = out.replacingOccurrences(of: "\t", with: "\\t")
        return out.replacingOccurrences(of: "\r", with: "\\r")
    }

    /// 统一包装: import SwiftUI + struct Preview: View + #Preview
    static func wrap(body: [String]) -> String {
        var lines = ["import SwiftUI", "", "struct Preview: View {", "    var body: some View {"]
        for line in body { lines.append("        " + line) }
        lines.append(contentsOf: ["    }", "}", "", "#Preview {", "    Preview()", "}"])
        return lines.joined(separator: "\n")
    }

    /// 根据表单配置实时生成可编译代码
    static func generateCode(_ cfg: SGenComponentConfig) -> String {
        var base: [String] = []
        switch cfg.kind {
        case .text:
            base = ["Text(\"\(escape(cfg.text))\")"]
        case .button:
            base = ["Button(\"\(escape(cfg.text))\") {", "    // TODO: 添加按钮动作", "}"]
        case .image:
            base = ["Image(systemName: \"\(escape(cfg.systemImage))\")"]
        case .vstack:
            base = ["VStack(alignment: \(cfg.alignment.code), spacing: \(Int(cfg.spacing))) {",
                    "    Text(\"第一行\")", "    Text(\"第二行\")", "}"]
        case .hstack:
            base = ["HStack(spacing: \(Int(cfg.spacing))) {", "    Text(\"左\")", "    Text(\"右\")", "}"]
        case .list:
            base = ["List {", "    Text(\"项目一\")", "    Text(\"项目二\")", "}"]
        case .navigationStack:
            base = ["NavigationStack {", "    VStack {", "        Text(\"\(escape(cfg.text))\")",
                    "    }", "    .navigationTitle(\"标题\")", "}"]
        case .toggle:
            base = ["Toggle(\"\(escape(cfg.text))\", isOn: .constant(\(cfg.toggleOn)))"]
        case .slider:
            base = ["Slider(value: .constant(\(cfg.sliderValue)))"]
        case .stepper:
            base = ["Stepper(\"\(escape(cfg.text))\", value: .constant(\(cfg.stepperValue)))"]
        case .label:
            base = ["Label(\"\(escape(cfg.text))\", systemImage: \"\(escape(cfg.systemImage))\")"]
        case .spacer:
            base = ["Spacer()"]
        case .divider:
            base = ["Divider()"]
        case .progressView:
            base = ["ProgressView(\"\(escape(cfg.text))\")"]
        }

        var mods = [".font(\(cfg.font.code))", ".foregroundStyle(\(cfg.color.code))",
                    ".padding(\(Int(cfg.padding)))"]
        if cfg.useBackground {
            mods.append(".background(\(cfg.backgroundColor.code))")
            mods.append(".clipShape(RoundedRectangle(cornerRadius: \(Int(cfg.cornerRadius))))")
        }
        mods.append(".frame(maxWidth: .infinity, alignment: \(cfg.alignment.code))")
        return wrap(body: base + mods)
    }
}

// MARK: - 内置模板

struct SGenTemplate: Identifiable, Hashable {
    let id: UUID
    let name: String
    let icon: String
    let config: SGenComponentConfig
    let code: String

    init(id: UUID = UUID(), name: String, icon: String, config: SGenComponentConfig, code: String) {
        self.id = id; self.name = name; self.icon = icon; self.config = config; self.code = code
    }
}

enum SGenTemplates {
    static let all: [SGenTemplate] = [loginCard, settingsRow, statCard, emptyState]

    static let loginCard = SGenTemplate(
        name: "登录卡片", icon: "lock.shield",
        config: SGenComponentConfig(kind: .vstack, text: "Welcome Back", color: .blue, padding: 24, cornerRadius: 16,
                                    useBackground: true, backgroundColor: .blue, alignment: .center),
        code: SGenCodeGenerator.wrap(body: [
            "VStack(spacing: 16) {", "    Image(systemName: \"lock.shield\")",
            "        .font(.largeTitle)", "        .foregroundStyle(.blue)",
            "    Text(\"Welcome Back\")", "        .font(.title.bold())",
            "    TextField(\"Email\", text: .constant(\"\"))", "        .textFieldStyle(.roundedBorder)",
            "    SecureField(\"Password\", text: .constant(\"\"))", "        .textFieldStyle(.roundedBorder)",
            "    Button(\"Sign In\") { }", "        .buttonStyle(.borderedProminent)", "}",
            ".padding(24)", ".background(.blue.opacity(0.08))",
            ".clipShape(RoundedRectangle(cornerRadius: 16))"
        ])
    )

    static let settingsRow = SGenTemplate(
        name: "设置项行", icon: "gearshape.fill",
        config: SGenComponentConfig(kind: .hstack, text: "Notifications", padding: 12, alignment: .leading, spacing: 12),
        code: SGenCodeGenerator.wrap(body: [
            "HStack(spacing: 12) {", "    Image(systemName: \"gearshape.fill\")", "        .foregroundStyle(.blue)",
            "    VStack(alignment: .leading, spacing: 2) {", "        Text(\"Notifications\")",
            "            .font(.headline)", "        Text(\"Manage alerts\")", "            .font(.caption)",
            "            .foregroundStyle(.secondary)", "    }", "    Spacer()",
            "    Toggle(\"\", isOn: .constant(true))", "        .labelsHidden()", "}", ".padding(.horizontal)"
        ])
    )

    static let statCard = SGenTemplate(
        name: "统计卡", icon: "chart.bar.fill",
        config: SGenComponentConfig(kind: .vstack, text: "Revenue", color: .green, padding: 20, cornerRadius: 16,
                                    useBackground: true, backgroundColor: .green,
                                    alignment: .leading, spacing: 8),
        code: SGenCodeGenerator.wrap(body: [
            "VStack(alignment: .leading, spacing: 8) {", "    Text(\"Revenue\")",
            "        .font(.subheadline)", "        .foregroundStyle(.secondary)",
            "    Text(\"$12,480\")", "        .font(.title.bold())",
            "    HStack(spacing: 4) {", "        Image(systemName: \"arrow.up.right\")",
            "        Text(\"12.5% vs last month\")", "            .font(.caption)", "    }",
            "    .foregroundStyle(.green)", "}", ".padding(20)",
            ".background(.green.opacity(0.1))", ".clipShape(RoundedRectangle(cornerRadius: 16))"
        ])
    )

    static let emptyState = SGenTemplate(
        name: "空状态", icon: "tray",
        config: SGenComponentConfig(kind: .vstack, text: "Nothing Here Yet", padding: 32, alignment: .center, spacing: 12),
        code: SGenCodeGenerator.wrap(body: [
            "VStack(spacing: 12) {", "    Image(systemName: \"tray\")", "        .font(.system(size: 48))",
            "        .foregroundStyle(.secondary)", "    Text(\"Nothing Here Yet\")", "        .font(.headline)",
            "    Text(\"Your items will appear here.\")", "        .font(.subheadline)",
            "        .foregroundStyle(.secondary)", "    Button(\"Add New\") { }",
            "        .buttonStyle(.borderedProminent)", "}", ".padding(32)", ".frame(maxWidth: .infinity)"
        ])
    )
}

// MARK: - 片段模型 + 持久化 Store

struct SGenSnippet: Identifiable, Codable, Hashable {
    var id: UUID = UUID()
    var name: String
    var code: String
    var createdAt: Date = Date()
}

@MainActor
final class SGenStore: ObservableObject {
    @Published var snippets: [SGenSnippet] = SGenStore.loadSnippets()
    private static let storageKey = "SwiftUISnippetGen.snippets.v1"

    nonisolated init() {}

    nonisolated private static func loadSnippets() -> [SGenSnippet] {
        guard let data = UserDefaults.standard.data(forKey: storageKey),
              let decoded = try? JSONDecoder().decode([SGenSnippet].self, from: data) else { return [] }
        return decoded
    }

    private func persist() {
        guard let data = try? JSONEncoder().encode(snippets) else { return }
        UserDefaults.standard.set(data, forKey: SGenStore.storageKey)
    }

    func add(name: String, code: String) {
        snippets.insert(SGenSnippet(name: name, code: code), at: 0)
        persist()
    }

    func update(_ snippet: SGenSnippet, name: String, code: String) {
        guard let i = snippets.firstIndex(where: { $0.id == snippet.id }) else { return }
        snippets[i].name = name
        snippets[i].code = code
        persist()
    }

    func delete(_ snippet: SGenSnippet) {
        snippets.removeAll { $0.id == snippet.id }
        persist()
    }
}
