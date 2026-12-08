//
//  WidgetStudioCore.swift
//  DSHMobile — 小组件设计器（纯 SwiftUI 仿真预览，不含 WidgetKit）
//
//  所有预览均为本地 SwiftUI 绘制，不接入 WidgetKit 框架、不依赖 App Extension。
//  仅使用系统框架 SwiftUI / Foundation / UIKit，兼容 iOS 17+ 与 Xcode 16.4。
//

import SwiftUI
import Foundation
import UIKit

// MARK: - 枚举定义

enum WidgetStudioSize: String, CaseIterable, Identifiable {
    case small = "小号"
    case medium = "中号"
    case large = "大号"
    case lockScreen = "锁屏"

    var id: String { rawValue }

    var symbol: String {
        switch self {
        case .small: return "square"
        case .medium: return "rectangle"
        case .large: return "rectangle.inset.filled"
        case .lockScreen: return "lock"
        }
    }

    var previewSize: CGSize {
        switch self {
        case .small: return CGSize(width: 168, height: 168)
        case .medium: return CGSize(width: 330, height: 168)
        case .large: return CGSize(width: 330, height: 340)
        case .lockScreen: return CGSize(width: 330, height: 96)
        }
    }
}

enum WidgetStudioTheme: String, CaseIterable, Identifiable {
    case indigo = "靛蓝"
    case teal = "青绿"
    case orange = "暖橙"
    case rose = "玫红"
    case graphite = "石墨"

    var id: String { rawValue }

    var color: Color {
        switch self {
        case .indigo: return Color.indigo
        case .teal: return Color.teal
        case .orange: return Color.orange
        case .rose: return Color.pink
        case .graphite: return Color.gray
        }
    }
}

enum WidgetStudioField: String, CaseIterable, Identifiable {
    case title = "标题"
    case summary = "摘要"
    case progress = "进度"
    case updatedAt = "更新时间"
    case badge = "角标"

    var id: String { rawValue }
}

enum WidgetStudioRefresh: String, CaseIterable, Identifiable {
    case fifteen = "15 分钟"
    case thirty = "30 分钟"
    case hourly = "1 小时"
    case manual = "手动刷新"

    var id: String { rawValue }

    var minutes: Int {
        switch self {
        case .fifteen: return 15
        case .thirty: return 30
        case .hourly: return 60
        case .manual: return 0
        }
    }
}

// MARK: - 配置模型

struct WidgetStudioConfiguration {
    var size: WidgetStudioSize = .small
    var theme: WidgetStudioTheme = .indigo
    var refresh: WidgetStudioRefresh = .thirty
    var fields: Set<WidgetStudioField> = [.title, .summary, .progress]
    var title: String = "今日进度"
    var summary: String = "保持节奏，继续前进"
    var badge: String = "DSH"
    var progress: Double = 0.68
    var deepLink: String = "dshmobile://widget/open?source=small"
    var useMaterial: Bool = true
    var useCustomAccent: Bool = false
    var customAccent: Color = .purple

    var accentColor: Color {
        useCustomAccent ? customAccent : theme.color
    }

    func has(_ field: WidgetStudioField) -> Bool {
        fields.contains(field)
    }

    static func exportJSON(_ config: WidgetStudioConfiguration) -> String {
        let payload: [String: Any] = [
            "schemaVersion": 1,
            "previewOnly": true,
            "size": config.size.rawValue,
            "theme": config.theme.rawValue,
            "accentSource": config.useCustomAccent ? "custom" : "theme",
            "refreshMinutes": config.refresh.minutes,
            "fields": config.fields.map { $0.rawValue }.sorted(),
            "content": [
                "title": config.title,
                "summary": config.summary,
                "badge": config.badge,
                "progress": config.progress
            ],
            "deepLink": config.deepLink
        ]
        guard let data = try? JSONSerialization.data(
            withJSONObject: payload,
            options: [.prettyPrinted, .sortedKeys]
        ), let text = String(data: data, encoding: .utf8) else {
            return "{}"
        }
        return text
    }
}

// MARK: - 小组件仿真卡片

struct WidgetStudioWidgetFace: View {
    let config: WidgetStudioConfiguration

    var body: some View {
        Group {
            switch config.size {
            case .small: smallFace
            case .medium: mediumFace
            case .large: largeFace
            case .lockScreen: lockFace
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
        .shadow(color: Color.black.opacity(0.18), radius: 12, y: 6)
    }

    @ViewBuilder
    private var smallFace: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Image(systemName: "sparkles.rectangle.stack")
                    .font(.system(size: 15, weight: .semibold))
                Spacer(minLength: 4)
                if config.has(.badge) {
                    Text(config.badge)
                        .font(.caption2.weight(.bold))
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(config.accentColor.opacity(0.28), in: Capsule())
                }
            }
            if config.has(.title) {
                Text(config.title).font(.system(size: 17, weight: .bold)).lineLimit(2)
            }
            if config.has(.summary) {
                Text(config.summary).font(.caption).foregroundStyle(.secondary).lineLimit(2)
            }
            Spacer(minLength: 0)
            if config.has(.progress) { progressBlock }
            if config.has(.updatedAt) { updatedBlock }
        }
        .padding(14)
        .frame(width: config.size.previewSize.width, height: config.size.previewSize.height)
        .background(surface)
        .overlay {
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .stroke(Color.white.opacity(0.24), lineWidth: 1)
        }
    }

    @ViewBuilder
    private var mediumFace: some View {
        HStack(spacing: 14) {
            ZStack {
                Circle().fill(config.accentColor.opacity(0.3))
                Image(systemName: "gauge.medium").font(.system(size: 24, weight: .semibold))
            }
            .frame(width: 58, height: 58)
            VStack(alignment: .leading, spacing: 7) {
                if config.has(.title) {
                    Text(config.title).font(.system(size: 17, weight: .bold)).lineLimit(1)
                }
                if config.has(.summary) {
                    Text(config.summary).font(.caption).foregroundStyle(.secondary).lineLimit(2)
                }
                if config.has(.progress) { progressBlock }
                if config.has(.updatedAt) { updatedBlock }
            }
            Spacer(minLength: 0)
        }
        .padding(16)
        .frame(width: config.size.previewSize.width, height: config.size.previewSize.height)
        .background(surface)
        .overlay {
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .stroke(Color.white.opacity(0.24), lineWidth: 1)
        }
    }

    @ViewBuilder
    private var largeFace: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Label("桌面小组件", systemImage: "square.grid.2x2")
                    .font(.caption.weight(.semibold))
                Spacer(minLength: 4)
                if config.has(.badge) {
                    Text(config.badge).font(.caption2.weight(.bold))
                        .padding(.horizontal, 6).padding(.vertical, 2)
                        .background(config.accentColor.opacity(0.28), in: Capsule())
                }
            }
            if config.has(.title) {
                Text(config.title).font(.system(size: 24, weight: .bold)).lineLimit(2)
            }
            if config.has(.summary) {
                Text(config.summary).font(.subheadline).foregroundStyle(.secondary).lineLimit(3)
            }
            if config.has(.progress) {
                progressBlock
                Text("完成 \(Int(config.progress * 100))%")
                    .font(.caption2).foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
            HStack(spacing: 8) {
                Image(systemName: "clock.arrow.circlepath").font(.caption)
                Text(config.refresh.rawValue).font(.caption2)
                if config.has(.updatedAt) { Text("· 刚刚更新").font(.caption2) }
            }
            .foregroundStyle(.secondary)
        }
        .padding(18)
        .frame(width: config.size.previewSize.width, height: config.size.previewSize.height)
        .background(surface)
        .overlay {
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .stroke(Color.white.opacity(0.24), lineWidth: 1)
        }
    }

    @ViewBuilder
    private var lockFace: some View {
        HStack(spacing: 12) {
            Image(systemName: "lock.fill").font(.system(size: 16, weight: .semibold))
            VStack(alignment: .leading, spacing: 3) {
                if config.has(.title) {
                    Text(config.title).font(.system(size: 14, weight: .semibold)).lineLimit(1)
                }
                if config.has(.summary) {
                    Text(config.summary).font(.caption2).foregroundStyle(.secondary).lineLimit(1)
                }
            }
            Spacer(minLength: 4)
            if config.has(.badge) {
                Text(config.badge).font(.caption2.weight(.bold))
                    .padding(.horizontal, 6).padding(.vertical, 2)
                    .background(config.accentColor.opacity(0.28), in: Capsule())
            }
        }
        .padding(.horizontal, 16)
        .frame(width: config.size.previewSize.width, height: config.size.previewSize.height)
        .background(surface)
        .overlay {
            Capsule().stroke(Color.white.opacity(0.24), lineWidth: 1)
        }
        .clipShape(Capsule())
    }

    @ViewBuilder
    private var surface: some View {
        if config.useMaterial {
            ZStack {
                RoundedRectangle(cornerRadius: 20, style: .continuous)
                    .fill(config.accentColor.opacity(0.16))
            }
            .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        } else {
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .fill(LinearGradient(
                    colors: [config.accentColor.opacity(0.42), config.accentColor.opacity(0.12)],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                ))
        }
    }

    private var progressBlock: some View {
        ProgressView(value: config.progress)
            .tint(config.accentColor)
            .padding(.vertical, 2)
    }

    private var updatedBlock: some View {
        Text("刚刚更新 · \(config.refresh.rawValue)")
            .font(.caption2)
            .foregroundStyle(.secondary)
            .lineLimit(1)
    }
}
