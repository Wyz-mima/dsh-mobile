import SwiftUI
import UIKit

// ============================================================================
// MotionShowcaseView.swift
// DSHMobile · 行为级动效的演示宿主（数据全部来自 ChatViewModel，不是静态 demo）
//
// 接入：在 FeaturesHubView 中加一个 @State private var showMotion = false，
//       增加一行 hubRow 并在 .sheet(isPresented:) 中呈现 MotionShowcaseView()。
//       ChatViewModel 通过 @EnvironmentObject 自动传递到 sheet 内部。
// 说明：本文件依赖 MotionComponents.swift 与工程已有的 Models.swift。
// ============================================================================

struct MotionShowcaseView: View {
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var vm: ChatViewModel

    @State private var isLoading = false
    @State private var statusText = "试试拖拽、倾斜或下拉卡片"
    @State private var showParallax = false

    var body: some View {
        NavigationStack {
            ScrollView(.vertical) {
                VStack(alignment: .leading, spacing: 20) {
                    statisticsSection
                    dragSection
                    tiltSection
                    pullSection
                    sharedSection
                    skeletonSection
                    parallaxSection
                    statusFooter
                }
                .padding(16)
            }
            .background(Color(uiColor: .systemGroupedBackground))
            .navigationTitle("交互动效实验室")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("完成") { dismiss() }
                }
            }
            .sheet(isPresented: $showParallax) {
                ParallaxHeaderDemoView()
            }
        }
    }

    // MARK: 真实数据 · 数字滚动

    private var statisticsSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            sectionHeader("数字滚动", systemImage: "number")
            HStack(spacing: 10) {
                statCard("会话", Double(vm.sessions.count), 0)
                statCard("消息", Double(totalMessages), 0)
                statCard("端点", Double(vm.settings.endpoints.count), 0)
            }
            Text("数值直接来自 ChatViewModel，新建会话或发送消息后会滚动到新值。")
                .font(.caption2)
                .foregroundStyle(.secondary)
        }
    }

    /// 显式给闭包参数标注类型，避免 flatMap 泛型推断拖慢类型检查。
    private var totalMessages: Int {
        let messages: [ChatMessage] = vm.sessions.flatMap { (session: ChatSession) in session.messages }
        return messages.count
    }

    private func statCard(_ title: String, _ value: Double, _ decimals: Int) -> some View {
        VStack(spacing: 4) {
            RollingNumber(value, decimals: decimals)
                .font(.title2.weight(.bold))
            Text(title)
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 14)
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 14))
    }

    // MARK: 弹簧拖拽卡片

    private var dragSection: some View {
        // 捕获 binding 而非 self，闭包更新 @State 时不依赖捕获整个 View。
        let status = $statusText
        return VStack(alignment: .leading, spacing: 10) {
            sectionHeader("弹簧拖拽卡片", systemImage: "hand.drag")

            SpringDragCard(
                axes: .horizontal,
                snapDistance: 70,
                dismissDistance: 180,
                onFling: { _ in
                    status.wrappedValue = "卡片已甩出：可在此调用 vm.deleteSession(...)"
                    MotionHaptics.notify(.success)
                },
                onSnap: {
                    status.wrappedValue = "卡片吸附到一侧"
                }
            ) {
                HStack(spacing: 12) {
                    Image(systemName: "arrow.left.and.right")
                        .font(.title2)
                        .foregroundStyle(.blue)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(vm.current.title)
                            .font(.subheadline.weight(.semibold))
                        Text("左右拖拽：松手回中 / 吸附 / 甩出")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                }
                .padding(14)
                .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 16))
            }
        }
    }

    // MARK: 3D 倾斜卡片

    private var tiltSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            sectionHeader("3D 倾斜卡片", systemImage: "rotate.3d")

            TiltCard3D(maxDegrees: 14, cornerRadius: 18) {
                VStack(alignment: .leading, spacing: 6) {
                    Image(systemName: "sparkles.rectangle.stack")
                        .font(.title)
                    Text("拖拽我试试 3D 倾斜")
                        .font(.headline)
                    Text("松手弹簧回正，点击有轻触觉反馈")
                        .font(.caption2)
                        .foregroundStyle(.white.opacity(0.75))
                }
                .foregroundStyle(.white)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(20)
                .background(
                    LinearGradient(
                        colors: [.indigo, .purple],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                )
            }
            .frame(height: 132)
        }
    }

    // MARK: 下拉放大 + 刷新

    private var pullSection: some View {
        let loading = $isLoading
        let status = $statusText
        return VStack(alignment: .leading, spacing: 10) {
            sectionHeader("下拉放大", systemImage: "arrow.down.to.line")

            PullToScale(threshold: 66, action: {
                loading.wrappedValue = true
                status.wrappedValue = "下拉触发：正在重新加载…"
                // @State 写入放在主线程，避免后台闭包直接改 UI 状态。
                DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) {
                    loading.wrappedValue = false
                    status.wrappedValue = "加载完成"
                    MotionHaptics.notify(.success)
                }
            }) {
                HStack {
                    Image(systemName: "arrow.down.circle")
                        .foregroundStyle(.teal)
                    Text("在列表顶部继续下拉，放大并触发刷新")
                        .font(.caption)
                }
                .padding(14)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 14))
            }
        }
    }

    // MARK: 共享元素页面转场

    private var sharedSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            sectionHeader("共享元素转场", systemImage: "square.grid.2x2")
            Text("点任意会话卡片，展开为详情；再点遮罩或关闭按钮返回。")
                .font(.caption2)
                .foregroundStyle(.secondary)

            MotionSharedElementGrid(
                items: Array(vm.sessions.prefix(4)),
                columns: 2,
                card: { (session: ChatSession) in sessionCard(session) },
                detail: { (session: ChatSession) in sessionDetail(session) }
            )
        }
    }

    @ViewBuilder
    private func sessionCard(_ session: ChatSession) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Image(systemName: "bubble.left.and.bubble.right")
                .font(.title3)
                .foregroundStyle(.blue)
            Text(session.title)
                .font(.subheadline.weight(.semibold))
                .lineLimit(1)
            Text("\(session.messages.count) 条消息")
                .font(.caption2)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(12)
        .frame(height: 104)
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 14))
    }

    @ViewBuilder
    private func sessionDetail(_ session: ChatSession) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 10) {
                Image(systemName: "bubble.left.and.bubble.right.fill")
                    .font(.title2)
                    .foregroundStyle(.blue)
                Text(session.title)
                    .font(.title3.bold())
            }
            Divider()
            Text("消息数：\(session.messages.count)")
                .font(.subheadline)
            Text("创建于：\(session.createdAt.formatted(date: .abbreviated, time: .shortened))")
                .font(.caption)
                .foregroundStyle(.secondary)
            Text("会话 ID：\(String(session.id.uuidString.prefix(8)))")
                .font(.caption2)
                .foregroundStyle(.tertiary)
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(20)
        .frame(height: 260)
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 20))
    }

    // MARK: 骨架屏

    @ViewBuilder
    private var skeletonSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            sectionHeader("骨架屏", systemImage: "square.dashed")
            if isLoading {
                MotionSkeletonChatRows(rows: 3)
                    .padding(12)
                    .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 14))
            } else {
                Button("模拟加载") {
                    isLoading = true
                }
                .buttonStyle(.bordered)
            }
        }
    }

    // MARK: 视差头图入口

    private var parallaxSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            sectionHeader("视差滚动头图", systemImage: "arrow.up.and.down")
            Button("打开视差头图演示") {
                showParallax = true
            }
            .buttonStyle(.bordered)
        }
    }

    private var statusFooter: some View {
        Text(statusText)
            .font(.caption)
            .foregroundStyle(.secondary)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.vertical, 8)
    }

    @ViewBuilder
    private func sectionHeader(_ title: String, systemImage: String) -> some View {
        Label(title, systemImage: systemImage)
            .font(.headline)
    }
}

// MARK: - 视差头图独立演示

/// 单独用 sheet 呈现，避免把 ParallaxHeader 内部的 ScrollView 嵌进外层 ScrollView。
struct ParallaxHeaderDemoView: View {
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var vm: ChatViewModel
    @State private var offset: CGFloat = 0

    var body: some View {
        let offsetBinding = $offset
        return NavigationStack {
            ParallaxHeader(
                headerHeight: 220,
                maxStretch: 52,
                onOffsetChange: { value in
                    offsetBinding.wrappedValue = value
                },
                background: {
                    LinearGradient(
                        colors: [.blue, .indigo, .purple],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                    .overlay {
                        VStack(spacing: 6) {
                            Image(systemName: "waveform.path.ecg")
                                .font(.system(size: 40))
                            Text("视差头图")
                                .font(.title2.bold())
                            Text("向上滚动，背景半速移动；顶部下拉会放大")
                                .font(.caption)
                        }
                        .foregroundStyle(.white)
                    }
                },
                content: {
                    LazyVStack(spacing: 10) {
                        ForEach(vm.sessions) { session in
                            sessionRow(session)
                        }
                    }
                    .padding()
                }
            )
            .navigationTitle("视差头图")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("完成") { dismiss() }
                }
            }
            .safeAreaInset(edge: .bottom) {
                Text("滚动偏移：\(Int(offset))")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 6)
            }
        }
    }

    @ViewBuilder
    private func sessionRow(_ session: ChatSession) -> some View {
        HStack {
            Image(systemName: "message")
                .foregroundStyle(.blue)
            Text(session.title)
                .font(.subheadline)
            Spacer()
            Text("\(session.messages.count) 条")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .padding(12)
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 12))
    }
}
