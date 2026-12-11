import SwiftUI
import CoreGraphics

/// 成就殿堂：勋章墙 + 等级环 + 详情 + 解锁动画
struct AchievementVaultView: View {
    @StateObject private var store: AchievementVaultStore
    @State private var selectedBadge: AchievementVaultBadge?
    @State private var glowActive = false
    @State private var bannerPulse = false

    @MainActor
    init() {
        _store = StateObject(wrappedValue: AchievementVaultStore())
    }

    @MainActor
    init(store: AchievementVaultStore) {
        _store = StateObject(wrappedValue: store)
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 24) {
                    levelHeader
                    unlockBanner
                    ForEach(AchievementVaultCategory.allCases) { category in
                        categorySection(category)
                    }
                    Text("勋章与解锁时间保存在本机；演示模式可一键注入模拟统计数据。")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
                .padding()
            }
            .navigationTitle("成就殿堂")
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("重置") { store.resetAll() }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button("演示模式") { store.runDemoMode() }
                }
            }
            .sheet(item: $selectedBadge) { badge in
                AchievementVaultBadgeDetailView(badge: badge, store: store)
                    .presentationDetents([.medium, .large])
            }
            .onAppear {
                store.refresh()
                glowActive = true
            }
        }
    }

    // MARK: 等级环
    private var levelHeader: some View {
        let level = store.level
        let tint = achievementVaultColor(hex: level.colorHex)
        return HStack(spacing: 18) {
            ZStack {
                AchievementVaultRingShape(progress: 1)
                    .stroke(Color.secondary.opacity(0.15), lineWidth: 10)
                AchievementVaultRingShape(progress: store.levelProgress)
                    .stroke(tint, lineWidth: 10)
                    .animation(.easeInOut(duration: 0.6), value: store.levelProgress)
                VStack(spacing: 0) {
                    Text("LV")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                    Text("\(store.unlockedCount)")
                        .font(.system(size: 26, weight: .bold, design: .rounded))
                    Text("/ \(store.badges.count)")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
            }
            .frame(width: 96, height: 96)

            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 6) {
                    Image(systemName: "crown.fill")
                    Text(level.title)
                        .font(.title3.bold())
                }
                .foregroundStyle(tint)

                Text("已解锁 \(store.unlockedCount) / \(store.badges.count) 枚勋章")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)

                if let next = level.next {
                    Text("再解锁 \(next.rawValue - store.unlockedCount) 枚晋升 \(next.title)")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                } else {
                    Text("已达最高等级，成就满贯！")
                        .font(.caption)
                        .foregroundStyle(tint)
                }
            }
            Spacer(minLength: 0)
        }
        .padding(16)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 18))
    }

    // MARK: 新解锁横幅
    private var unlockBanner: some View {
        Group {
            if let recent = store.recentlyUnlocked {
                AchievementVaultUnlockBanner(
                    badge: recent,
                    tint: achievementVaultColor(hex: recent.colorHex),
                    pulse: bannerPulse
                ) {
                    store.dismissRecentUnlock()
                }
                .transition(.move(edge: .top).combined(with: .opacity))
                .onAppear {
                    bannerPulse = true
                    store.scheduleAutoDismiss()
                }
            }
        }
        .animation(.spring(response: 0.45, dampingFraction: 0.75), value: store.recentlyUnlocked?.id)
    }

    // MARK: 分类区块
    private func categorySection(_ category: AchievementVaultCategory) -> some View {
        let items = store.badges.filter { $0.category == category }
        let unlocked = items.filter { store.unlockedIDs.contains($0.id) }.count
        let tint = achievementVaultColor(hex: category.colorHex)
        return VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 8) {
                Image(systemName: category.symbolName)
                    .foregroundStyle(tint)
                Text(category.rawValue)
                    .font(.headline)
                Spacer()
                Text("\(unlocked)/\(items.count)")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 96), spacing: 14)], spacing: 14) {
                ForEach(items) { badge in
                    badgeCell(badge)
                }
            }
        }
    }

    // MARK: 单枚勋章格
    private func badgeCell(_ badge: AchievementVaultBadge) -> some View {
        let progress = store.progress(for: badge)
        let tint = achievementVaultColor(hex: badge.colorHex)
        return Button {
            selectedBadge = badge
        } label: {
            VStack(spacing: 8) {
                ZStack {
                    Circle()
                        .fill(progress.isUnlocked ? tint.opacity(0.18) : Color.gray.opacity(0.12))
                    if progress.isUnlocked {
                        Circle()
                            .stroke(tint.opacity(0.55), lineWidth: 2)
                            .scaleEffect(glowActive ? 1.25 : 1.0)
                            .opacity(glowActive ? 0.05 : 0.5)
                            .animation(.easeInOut(duration: 1.6).repeatForever(autoreverses: false), value: glowActive)
                    }
                    Image(systemName: badge.symbolName)
                        .font(.system(size: 28, weight: .semibold))
                        .foregroundStyle(progress.isUnlocked ? tint : Color.gray.opacity(0.7))
                        .grayscale(progress.isUnlocked ? 0 : 1)
                    if !progress.isUnlocked {
                        Image(systemName: "lock.fill")
                            .font(.system(size: 10))
                            .foregroundStyle(.white)
                            .padding(4)
                            .background(Color.gray, in: Circle())
                            .offset(x: 24, y: 24)
                    }
                }
                .frame(width: 62, height: 62)

                Text(badge.name)
                    .font(.caption.weight(.medium))
                    .multilineTextAlignment(.center)
                    .lineLimit(2)
                    .foregroundStyle(progress.isUnlocked ? .primary : .secondary)

                if progress.isUnlocked {
                    Image(systemName: "checkmark.seal.fill")
                        .font(.caption2)
                        .foregroundStyle(tint)
                } else {
                    ProgressView(value: progress.fraction)
                        .tint(tint)
                        .frame(width: 72)
                }
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 12)
            .padding(.horizontal, 4)
            .background(.thinMaterial, in: RoundedRectangle(cornerRadius: 14))
        }
        .buttonStyle(.plain)
    }
}

// MARK: - 解锁横幅
struct AchievementVaultUnlockBanner: View {
    let badge: AchievementVaultBadge
    let tint: Color
    let pulse: Bool
    var onClose: () -> Void

    var body: some View {
        HStack(spacing: 12) {
            ZStack {
                Circle().fill(tint.opacity(0.18))
                Image(systemName: badge.symbolName)
                    .font(.system(size: 26, weight: .semibold))
                    .foregroundStyle(tint)
            }
            .frame(width: 48, height: 48)
            .scaleEffect(pulse ? 1.12 : 0.9)
            .animation(.spring(response: 0.42, dampingFraction: 0.5).repeatCount(3, autoreverses: true), value: pulse)

            VStack(alignment: .leading, spacing: 2) {
                Text("新勋章解锁")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Text(badge.name)
                    .font(.headline)
            }
            Spacer(minLength: 4)
            Button(action: onClose) {
                Image(systemName: "xmark.circle.fill")
                    .foregroundStyle(.secondary)
            }
            .buttonStyle(.plain)
        }
        .padding(14)
        .background(
            LinearGradient(
                colors: [tint.opacity(0.22), Color.clear],
                startPoint: .leading,
                endPoint: .trailing
            ),
            in: RoundedRectangle(cornerRadius: 14)
        )
        .overlay {
            RoundedRectangle(cornerRadius: 14)
                .stroke(tint.opacity(0.45), lineWidth: 1)
        }
    }
}

// MARK: - 自绘进度圆环
struct AchievementVaultRingShape: Shape {
    var progress: Double
    var lineWidth: CGFloat = 10

    func path(in rect: CGRect) -> Path {
        var path = Path()
        let radius = max(0, min(rect.width, rect.height) / 2 - lineWidth / 2)
        let center = CGPoint(x: rect.midX, y: rect.midY)
        let clamped = min(max(progress, 0), 1)
        let start = Angle.degrees(-90)
        let end = Angle.degrees(-90 + 360 * clamped)
        path.addArc(center: center, radius: radius, startAngle: start, endAngle: end, clockwise: false)
        return path
    }
}

// MARK: - 勋章详情
struct AchievementVaultBadgeDetailView: View {
    let badge: AchievementVaultBadge
    @ObservedObject var store: AchievementVaultStore
    @Environment(\.dismiss) private var dismiss

    private var progress: AchievementVaultProgress { store.progress(for: badge) }
    private var tint: Color { achievementVaultColor(hex: badge.colorHex) }

    var body: some View {
        VStack(spacing: 18) {
            HStack {
                Spacer()
                Button { dismiss() } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.title2)
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
            }

            Image(systemName: badge.symbolName)
                .font(.system(size: 54))
                .foregroundStyle(progress.isUnlocked ? tint : Color.gray)
                .grayscale(progress.isUnlocked ? 0 : 1)
                .padding(20)
                .background(tint.opacity(0.12), in: Circle())

            Text(badge.name)
                .font(.title2.bold())

            Text(badge.badgeDescription)
                .font(.body)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)

            VStack(alignment: .leading, spacing: 10) {
                detailRow(title: "类别", value: badge.category.rawValue)
                detailRow(title: "解锁条件", value: badge.condition.summary)
                detailRow(title: "当前进度", value: "\(min(progress.current, progress.threshold)) / \(progress.threshold)")
                detailRow(title: "状态", value: progress.isUnlocked ? "已解锁" : "未解锁")
                if let date = progress.unlockedAt {
                    detailRow(title: "解锁时间", value: Self.formatter.string(from: date))
                }
            }
            .padding()
            .background(.thinMaterial, in: RoundedRectangle(cornerRadius: 14))

            ProgressView(value: progress.fraction)
                .tint(tint)
                .scaleEffect(y: 1.6)

            Spacer()
        }
        .padding()
    }

    private func detailRow(title: String, value: String) -> some View {
        HStack {
            Text(title).foregroundStyle(.secondary)
            Spacer()
            Text(value).fontWeight(.medium)
        }
        .font(.subheadline)
    }

    private static let formatter: DateFormatter = {
        let f = DateFormatter()
        f.dateStyle = .medium
        f.timeStyle = .short
        return f
    }()
}
