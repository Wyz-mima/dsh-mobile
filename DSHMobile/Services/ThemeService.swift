import Foundation
import SwiftUI

// 主题引擎：多套配色，注入全局环境
enum AppTheme: String, Codable, CaseIterable, Identifiable {
    case midnight = "午夜蓝"
    case aurora = "极光紫"
    case forest = "森林绿"
    case sunset = "落日橙"
    case mono = "极简黑白"

    var id: String { rawValue }

    // 背景渐变三色
    var background: [Color] {
        switch self {
        case .midnight: return [Color(hex: "0b1020"), Color(hex: "141a35"), Color(hex: "0b1020")]
        case .aurora:   return [Color(hex: "1a0b2e"), Color(hex: "2d1b4e"), Color(hex: "1a0b2e")]
        case .forest:   return [Color(hex: "0a1a12"), Color(hex: "123024"), Color(hex: "0a1a12")]
        case .sunset:   return [Color(hex: "2a1206"), Color(hex: "4a2410"), Color(hex: "2a1206")]
        case .mono:     return [Color(hex: "0a0a0a"), Color(hex: "1a1a1a"), Color(hex: "0a0a0a")]
        }
    }

    var glowA: Color {
        switch self {
        case .midnight: return .blue
        case .aurora: return .purple
        case .forest: return .green
        case .sunset: return .orange
        case .mono: return .gray
        }
    }
    var glowB: Color {
        switch self {
        case .midnight: return .purple
        case .aurora: return .pink
        case .forest: return .teal
        case .sunset: return .red
        case .mono: return .secondary
        }
    }

    // 主强调色（按钮、chip 选中态）
    var accent: Color {
        switch self {
        case .midnight: return .blue
        case .aurora: return .purple
        case .forest: return .green
        case .sunset: return .orange
        case .mono: return .white
        }
    }
}

// 通过 EnvironmentKey 注入主题
struct ThemeKey: EnvironmentKey {
    static let defaultValue: AppTheme = .midnight
}
extension EnvironmentValues {
    var appTheme: AppTheme {
        get { self[ThemeKey.self] }
        set { self[ThemeKey.self] = newValue }
    }
}
