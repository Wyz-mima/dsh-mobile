import SwiftUI

// ============================================================================
// FluidGlassMotionLabView.swift
// DSHMobile · 流体玻璃动效演示宿主（配合 FluidGlassMotionKit.swift 使用）
//
// 接入：见同目录 README.md。视图不依赖 ChatViewModel，可直接 .sheet 呈现。
// body 只做小节拼装；每个 section 是独立小 View，避免超大表达式类型检查超时。
// ============================================================================

struct FluidGlassMotionLabView: View {
    @Environment(\.dismiss) private var dismiss
    @State private var status = "拖动气泡或折叠卡片，也可以从屏幕左缘滑出抽屉"
    @State private var immersive = false
    @State private var drawerOpen = false
    @State private var replaySeed = 0

    var body: some View {
        NavigationStack {
            FGGlassDrawer(isOpen: $drawerOpen, panel: { drawerPanel }) {
                ScrollView(.vertical) {
                    VStack(alignment: .leading, spacing: 22) {
                        introSection
                        bubbleSection
                        foldSection
                        toggleSection
                        typewriterSection
                        drawerSection
                        statusFooter
                    }
                    .padding(16)
                }
                .background(Color(uiColor: .systemGroupedBackground))
            }
            .navigationTitle("流体玻璃实验室")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("完成") { dismiss() }
                }
            }
        }
    }

    // MARK: - 顶部说明

    private var introSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            Label("液态玻璃 · 物理动效", systemImage: "drop.fill")
                .font(.title3.bold())
            FGCapabilityBadge()
            Text("组件全部基于 iOS 17 可编译 API；在 iOS 26 上自动获得液态玻璃，其余系统降级为毛玻璃。所有动画都尊重「减少动态效果」。")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }

    // MARK: - 流体气泡

    private var bubbleSection: some View {
        let status = $status
        return VStack(alignment: .leading, spacing: 12) {
            sectionHeader("流体弹性气泡", systemImage: "bubble.left.and.bubble.right")
            Text("左右拖动气泡：圆角随位移形变，越过阈值触发动作并弹性回位。")
                .font(.caption2)
                .foregroundStyle(.secondary)

            // 参数顺序：side → threshold → replyLabel → onReply → content
            FGFluidBubble(side: .leading, threshold: 92, replyLabel: "回复", onReply: {
                status.wrappedValue = "收到气泡「回复」手势"
                MotionHaptics.impact(.light)
            }) {
                Text("这条消息可以拖动，试试看 →")
                    .font(.subheadline)
            }

            FGFluidBubble(side: .trailing, threshold: 92, replyLabel: "引用", onReply: {
                status.wrappedValue = "收到气泡「引用」手势"
                MotionHaptics.impact(.light)
            }) {
                Text("我也可以拖，松手会弹性回位。")
                    .font(.subheadline)
            }
        }
    }

    // MARK: - 可拖拽折叠卡片

    private var foldSection: some View {
        // 参数顺序：title → subtitle → expanded → content
        FGFoldableAnswerCard(
            title: "为什么拖动时气泡会变形？",
            subtitle: "拖动顶部把手，或直接点标题折叠 / 展开",
            expanded: true
        ) {
            Text("形变来自自定义 Shape 的圆角插值：拖动侧被拉长，另一侧轻微收缩；松手后用 interactiveSpring 回弹。玻璃材质与形变共用同一个 Shape，因此边框始终贴合。")
                .font(.footnote)
                .foregroundStyle(.secondary)
            Text("内容只在展开时参与布局，折叠后不渲染正文，长列表滚动成本更低。")
                .font(.caption2)
                .foregroundStyle(.tertiary)
        }
    }

    // MARK: - 物理开关

    private var toggleSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            sectionHeader("物理手感开关", systemImage: "switch.2")
            // 参数顺序：title → isOn
            FGPhysicsToggle(title: "沉浸模式", isOn: $immersive)
            Text("旋钮跟手拉伸，越过中点切换，松手由弹簧收尾并给出选择反馈。当前：\(immersive ? "开" : "关")")
                .font(.caption2)
                .foregroundStyle(.secondary)
        }
    }

    // MARK: - 打字机 + 粒子

    private var typewriterSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            sectionHeader("打字机 + 粒子", systemImage: "text.cursor")
            // 参数顺序：text → duration → particleCount；.id 变化时重播
            FGTypewriterParticleText(
                text: "你好，这是流体玻璃与物理动效的组合演示。",
                duration: 2.2,
                particleCount: 8
            )
            .id(replaySeed)

            Button("重播打字动画") {
                replaySeed += 1
                MotionHaptics.impact(.light)
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
        }
    }

    // MARK: - 抽屉入口

    private var drawerSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            sectionHeader("手势驱动侧滑抽屉", systemImage: "sidebar.left")
            Text("从屏幕左缘 28pt 内右滑打开；左滑或点遮罩关闭。抽屉打开时主内容缩放并轻微右移，松手由阻尼弹簧落位。")
                .font(.caption2)
                .foregroundStyle(.secondary)
            Button("打开抽屉") { drawerOpen = true }
                .buttonStyle(.bordered)
        }
    }

    // MARK: - 抽屉面板

    @ViewBuilder
    private var drawerPanel: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Image(systemName: "drop.fill").foregroundStyle(Color.blue)
                Text("快捷面板").font(.headline)
                Spacer(minLength: 0)
                Button { drawerOpen = false } label: {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundStyle(Color.secondary)
                }
                .buttonStyle(.plain)
            }
            Divider()
            drawerRow("气泡回复", icon: "bubble.right") { status = "从抽屉选择：气泡回复" }
            drawerRow("折叠卡片", icon: "rectangle.on.rectangle") { status = "从抽屉选择：折叠卡片" }
            drawerRow("开关设置", icon: "switch.2") { status = "从抽屉选择：开关设置" }
            Spacer(minLength: 0)
            Text("宽度自适应，最大 320pt。")
                .font(.caption2)
                .foregroundStyle(.tertiary)
        }
        .padding(20)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(Color(uiColor: .systemBackground).opacity(0.55))
    }

    // 参数顺序：title → icon → action
    private func drawerRow(_ title: String, icon: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 10) {
                Image(systemName: icon)
                    .foregroundStyle(Color.blue)
                    .frame(width: 22)
                Text(title).font(.subheadline)
                Spacer(minLength: 0)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    // MARK: - 公共小组件

    private var statusFooter: some View {
        Text(status)
            .font(.caption)
            .foregroundStyle(.secondary)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.vertical, 6)
    }

    @ViewBuilder
    private func sectionHeader(_ title: String, systemImage: String) -> some View {
        Label(title, systemImage: systemImage)
            .font(.headline)
    }
}
