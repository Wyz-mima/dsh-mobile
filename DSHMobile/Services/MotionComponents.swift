import SwiftUI
import UIKit
import Foundation

// ============================================================================
// MotionComponents.swift
// DSHMobile · 行为级交互动效与手势系统（与既有 LiquidGlassViews.swift 互补）
//
// 设计约定：
// 1. 部署目标 iOS 17 / Swift 5.9，CI 为 Xcode 16.4 + iPhoneOS18.5 SDK。
//    本文件完全不使用 iOS 26 专属 API，因此不需要 #if compiler(>=6.2) 双保护；
//    若日后要叠加 glassEffect，请在业务侧按既有 LGCapability 的双保护写法处理。
// 2. 只依赖 SwiftUI / UIKit / Foundation；无第三方库，无 ObservableObject。
//    所有 @State 写入均发生在 SwiftUI 手势回调或 DispatchQueue.main.async 中，
//    从根源上规避 Swift 6 严格并发下的主线程隔离报错。
// 3. 每个动效都尊重 @Environment(\.accessibilityReduceMotion)。
// 4. 所有带默认值的构造参数，调用处均按声明顺序传递。
// ============================================================================

// MARK: - 0. 触觉反馈封装

/// 把 UIKit 的 FeedbackGenerator 收成一个无状态的门面。
/// SwiftUI 的 Button / gesture 回调本身就在主线程，直接调用 impact/notify 即可；
/// 后台线程请走 impactAsync（内部用 DispatchQueue.main.async 包裹）。
enum MotionHaptics {

    /// 碰撞反馈：拖拽吸附、甩出、卡片落位。
    static func impact(_ style: UIImpactFeedbackGenerator.FeedbackStyle = .medium) {
        let generator = UIImpactFeedbackGenerator(style: style)
        generator.impactOccurred()
    }

    /// 通知反馈：操作成功 / 失败 / 警告。
    static func notify(_ type: UINotificationFeedbackGenerator.FeedbackType) {
        let generator = UINotificationFeedbackGenerator()
        generator.notificationOccurred(type)
    }

    /// 选择器反馈：越过阈值、切换档位。
    static func selection() {
        let generator = UISelectionFeedbackGenerator()
        generator.selectionChanged()
    }

    /// 任意线程安全入口：后台线程自动切回主线程执行反馈。
    static func impactAsync(_ style: UIImpactFeedbackGenerator.FeedbackStyle = .medium) {
        DispatchQueue.main.async {
            impact(style)
        }
    }
}

// MARK: - 1. 弹簧拖拽卡片（拖拽 / 吸附 / 甩出）

/// 拖拽方向。
enum MotionAxis {
    case horizontal
    case vertical
}

/// 可拖拽卡片：松手后按预测速度判定「回中 / 吸附到一侧 / 甩出」。
/// 典型用法：会话卡片左滑归档、消息卡片右滑置顶、工具卡片甩入回收区。
struct SpringDragCard<Content: View>: View {
    let content: Content
    let axes: MotionAxis
    let snapDistance: CGFloat
    let dismissDistance: CGFloat
    let onFling: ((CGSize) -> Void)?
    let onSnap: (() -> Void)?

    @State private var offset: CGSize = .zero
    @State private var isDragging = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    init(axes: MotionAxis = .horizontal,
         snapDistance: CGFloat = 90,
         dismissDistance: CGFloat = 220,
         onFling: ((CGSize) -> Void)? = nil,
         onSnap: (() -> Void)? = nil,
         @ViewBuilder content: () -> Content) {
        self.axes = axes
        self.snapDistance = snapDistance
        self.dismissDistance = dismissDistance
        self.onFling = onFling
        self.onSnap = onSnap
        self.content = content()
    }

    var body: some View {
        content
            .offset(offset)
            .scaleEffect(isDragging ? 1.02 : 1.0)
            .shadow(radius: isDragging ? 14 : 3)
            .gesture(
                DragGesture(minimumDistance: 6)
                    .onChanged { value in
                        isDragging = true
                        offset = projected(value.translation)
                    }
                    .onEnded { value in
                        isDragging = false
                        resolve(value)
                    }
            )
    }

    /// 把二维位移投影到允许的轴上。
    private func projected(_ translation: CGSize) -> CGSize {
        switch axes {
        case .horizontal: return CGSize(width: translation.width, height: 0)
        case .vertical: return CGSize(width: 0, height: translation.height)
        }
    }

    /// 取出当前轴上的标量值。
    private func scalar(_ size: CGSize) -> CGFloat {
        switch axes {
        case .horizontal: return size.width
        case .vertical: return size.height
        }
    }

    /// 把标量值还原成 CGSize。
    private func size(_ value: CGFloat) -> CGSize {
        switch axes {
        case .horizontal: return CGSize(width: value, height: 0)
        case .vertical: return CGSize(width: 0, height: value)
        }
    }

    /// 用「预测终点位移」与「当前位移」中较大的一个作为判定依据。
    private func resolve(_ value: DragGesture.Value) {
        let predicted = scalar(value.predictedEndTranslation)
        let current = scalar(offset)
        let dominant = abs(predicted) > abs(current) ? predicted : current
        let magnitude = abs(dominant)

        if magnitude >= dismissDistance {
            fling(direction: dominant >= 0 ? 1 : -1)
        } else if magnitude >= snapDistance {
            snap(to: dominant >= 0 ? snapDistance : -snapDistance)
        } else {
            recenter()
        }
    }

    /// 甩出：先飞出屏幕，再在回调后无动画复位，便于宿主做删除 / 归档。
    private func fling(direction: CGFloat) {
        // 只捕获局部值，不捕获 self，避免逃逸闭包持有整个 View。
        let travel = size(direction * 520)
        let handler = onFling
        let binding = $offset
        MotionHaptics.impact(.medium)
        withAnimation(reduceMotion ? nil : .easeOut(duration: 0.26)) {
            offset = travel
        }
        let delay: Double = reduceMotion ? 0.02 : 0.30
        DispatchQueue.main.asyncAfter(deadline: .now() + delay) {
            handler?(travel)
            withAnimation(nil) {
                binding.wrappedValue = .zero
            }
        }
    }

    /// 吸附：停在阈值位置并给一次轻反馈。
    private func snap(to value: CGFloat) {
        let handler = onSnap
        MotionHaptics.impact(.soft)
        withAnimation(reduceMotion ? nil : .spring(response: 0.32, dampingFraction: 0.68)) {
            offset = size(value)
        }
        handler?()
    }

    /// 回中。
    private func recenter() {
        withAnimation(reduceMotion ? nil : .spring(response: 0.30, dampingFraction: 0.80)) {
            offset = .zero
        }
    }
}

// MARK: - 2. 视差滚动头图

/// 读取滚动偏移的 PreferenceKey（单个发射源，reduce 直接取最新值）。
struct MotionScrollOffsetKey: PreferenceKey {
    static var defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) {
        value = nextValue()
    }
}

/// 视差头图：背景只以一半速度跟随滚动，顶部下拉时轻微放大。
/// onOffsetChange 回传的是原始 scrollY：向下滚动为负，顶部橡皮筋为正。
struct ParallaxHeader<Background: View, Content: View>: View {
    let headerHeight: CGFloat
    let maxStretch: CGFloat
    let onOffsetChange: ((CGFloat) -> Void)?
    let background: Background
    let content: Content

    @State private var scrollY: CGFloat = 0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    init(headerHeight: CGFloat = 220,
         maxStretch: CGFloat = 60,
         onOffsetChange: ((CGFloat) -> Void)? = nil,
         @ViewBuilder background: () -> Background,
         @ViewBuilder content: () -> Content) {
        self.headerHeight = headerHeight
        self.maxStretch = maxStretch
        self.onOffsetChange = onOffsetChange
        self.background = background()
        self.content = content()
    }

    var body: some View {
        ScrollView(.vertical) {
            VStack(spacing: 0) {
                offsetProbe
                headerLayer
                content
            }
        }
        .coordinateSpace(name: "dsh_motion_parallax")
        .onPreferenceChange(MotionScrollOffsetKey.self) { value in
            scrollY = value
            onOffsetChange?(value)
        }
    }

    /// 零高度的探针，用命名坐标空间换取滚动位置。
    private var offsetProbe: some View {
        GeometryReader { geometry in
            Color.clear.preference(
                key: MotionScrollOffsetKey.self,
                value: geometry.frame(in: .named("dsh_motion_parallax")).minY
            )
        }
        .frame(height: 0)
    }

    /// 背景层：半速位移 + 下拉缩放；减少动态效果时完全静置。
    private var headerLayer: some View {
        let pull = max(0, min(scrollY, maxStretch))
        let shift = max(-headerHeight, min(scrollY, 0))

        return background
            .frame(height: headerHeight)
            .scaleEffect(reduceMotion ? 1 : 1 + pull / headerHeight)
            .offset(y: reduceMotion ? 0 : shift * 0.5)
            .clipped()
    }
}

// MARK: - 3. 数字滚动计数

/// 真实数据驱动的数字滚动：调用方传入目标值，内部用 Animatable 桥接插值。
struct RollingNumber: View {
    let value: Double
    let decimals: Int
    let duration: Double
    let suffix: String

    @State private var proxy: Double = 0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    init(_ value: Double,
         decimals: Int = 0,
         duration: Double = 0.9,
         suffix: String = "") {
        self.value = value
        self.decimals = decimals
        self.duration = duration
        self.suffix = suffix
    }

    var body: some View {
        RollingNumberText(value: proxy, decimals: decimals, suffix: suffix)
            .monospacedDigit()
            .onAppear {
                guard !reduceMotion else {
                    proxy = value
                    return
                }
                withAnimation(.easeOut(duration: duration).delay(0.05)) {
                    proxy = value
                }
            }
            .onChange(of: value) { _, newValue in
                guard !reduceMotion else {
                    proxy = newValue
                    return
                }
                withAnimation(.easeOut(duration: duration)) {
                    proxy = newValue
                }
            }
    }
}

/// 把插值数值直接放在 body 里绘制，动画才能逐帧生效。
private struct RollingNumberText: View, Animatable {
    var value: Double
    var decimals: Int
    var suffix: String

    var animatableData: Double {
        get { value }
        set { value = newValue }
    }

    var body: some View {
        Text(display)
    }

    private var display: String {
        let text = String(format: "%.\(decimals)f", value)
        return text + suffix
    }
}

// MARK: - 4. 骨架屏加载动画

/// 单根流光骨架条。宽度与高度由调用方指定，shimmer 只在同一条形内部裁剪。
struct MotionSkeletonBar: View {
    let width: CGFloat
    let height: CGFloat
    let cornerRadius: CGFloat

    @State private var shimmer = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    init(width: CGFloat, height: CGFloat = 12, cornerRadius: CGFloat = 6) {
        self.width = width
        self.height = height
        self.cornerRadius = cornerRadius
    }

    var body: some View {
        RoundedRectangle(cornerRadius: cornerRadius)
            .fill(Color.secondary.opacity(0.16))
            .overlay {
                RoundedRectangle(cornerRadius: cornerRadius)
                    .fill(shimmerGradient)
                    .offset(x: shimmer ? width : -width)
            }
            .clipShape(RoundedRectangle(cornerRadius: cornerRadius))
            .frame(width: width, height: height)
            .onAppear {
                guard !reduceMotion else { return }
                withAnimation(.linear(duration: 1.25).repeatForever(autoreverses: false)) {
                    shimmer = true
                }
            }
    }

    /// 显式声明颜色数组类型，避免 SwiftUI 表达式类型推断超时。
    private var shimmerGradient: LinearGradient {
        let colors: [Color] = [.clear, .white.opacity(0.55), .clear]
        return LinearGradient(colors: colors, startPoint: .leading, endPoint: .trailing)
    }
}

/// 仿聊天消息列表的骨架屏，可直接替换对话框的 loading 占位。
struct MotionSkeletonChatRows: View {
    let rows: Int

    init(rows: Int = 3) {
        self.rows = rows
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            ForEach(0..<rows, id: \.self) { index in
                row(index)
            }
        }
    }

    @ViewBuilder
    private func row(_ index: Int) -> some View {
        HStack(alignment: .top, spacing: 10) {
            MotionSkeletonBar(width: 34, height: 34, cornerRadius: 17)
            VStack(alignment: .leading, spacing: 8) {
                MotionSkeletonBar(width: index % 2 == 0 ? 150 : 108, height: 10, cornerRadius: 5)
                MotionSkeletonBar(width: index % 2 == 0 ? 210 : 168, height: 10, cornerRadius: 5)
                if index % 2 == 1 {
                    MotionSkeletonBar(width: 88, height: 10, cornerRadius: 5)
                }
            }
        }
    }
}

// MARK: - 5. 下拉放大效果

/// 套在头图 / 横幅上：列表顶部继续下拉时放大视图，越过阈值给一次选择反馈并触发 action。
/// 使用 simultaneousGesture 而非 gesture，避免与外层 ScrollView 的滚动手势抢占。
struct PullToScale<Content: View>: View {
    let content: Content
    let threshold: CGFloat
    let action: () -> Void

    @State private var pull: CGFloat = 0
    @State private var armed = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    init(threshold: CGFloat = 72,
         action: @escaping () -> Void,
         @ViewBuilder content: () -> Content) {
        self.threshold = threshold
        self.action = action
        self.content = content()
    }

    var body: some View {
        content
            .scaleEffect(reduceMotion ? 1 : 1 + min(pull, threshold) / 480)
            .offset(y: reduceMotion ? 0 : min(pull, threshold) * 0.32)
            .simultaneousGesture(
                DragGesture(minimumDistance: 8)
                    .onChanged { value in
                        update(distance: max(0, value.translation.height))
                    }
                    .onEnded { _ in
                        finish()
                    }
            )
    }

    /// 只有首次越过阈值的瞬间才给触觉反馈，避免逐帧抖动。
    private func update(distance: CGFloat) {
        pull = min(distance, threshold * 1.5)
        let nowArmed = distance >= threshold
        if nowArmed != armed {
            armed = nowArmed
            MotionHaptics.selection()
        }
    }

    private func finish() {
        let shouldFire = armed
        armed = false
        withAnimation(reduceMotion ? nil : .interactiveSpring(response: 0.32, dampingFraction: 0.78)) {
            pull = 0
        }
        if shouldFire {
            action()
        }
    }
}

// MARK: - 6. 可旋转的 3D 倾斜卡片

/// 拖拽卡片时按位移换算 X/Y 轴倾角，并叠加随倾角变化的高光；松手弹簧回正。
struct TiltCard3D<Content: View>: View {
    let content: Content
    let maxDegrees: CGFloat
    let cornerRadius: CGFloat

    @State private var tiltX: CGFloat = 0
    @State private var tiltY: CGFloat = 0
    @State private var dragging = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    init(maxDegrees: CGFloat = 12,
         cornerRadius: CGFloat = 20,
         @ViewBuilder content: () -> Content) {
        self.maxDegrees = maxDegrees
        self.cornerRadius = cornerRadius
        self.content = content()
    }

    var body: some View {
        ZStack {
            content
            highlight
        }
        .clipShape(RoundedRectangle(cornerRadius: cornerRadius))
        .rotation3DEffect(
            .degrees(Double(tiltX)),
            axis: (x: 1.0, y: 0.0, z: 0.0),
            perspective: 0.85
        )
        .rotation3DEffect(
            .degrees(Double(tiltY)),
            axis: (x: 0.0, y: 1.0, z: 0.0),
            perspective: 0.85
        )
        .gesture(
            DragGesture(minimumDistance: 2)
                .onChanged { value in
                    guard !reduceMotion else { return }
                    dragging = true
                    tiltX = clamp(-value.translation.height / 14)
                    tiltY = clamp(value.translation.width / 14)
                }
                .onEnded { _ in
                    dragging = false
                    withAnimation(reduceMotion ? nil : .interactiveSpring(response: 0.35, dampingFraction: 0.70)) {
                        tiltX = 0
                        tiltY = 0
                    }
                }
        )
        .onTapGesture {
            MotionHaptics.impact(.light)
        }
    }

    /// 斜向高光，拖拽时更亮。
    private var highlight: some View {
        let colors: [Color] = [.white.opacity(0.38), .clear]
        return LinearGradient(colors: colors, startPoint: .topLeading, endPoint: .bottomTrailing)
            .opacity(dragging ? 0.85 : 0.22)
            .allowsHitTesting(false)
    }

    private func clamp(_ value: CGFloat) -> CGFloat {
        min(maxDegrees, max(-maxDegrees, value))
    }
}

// MARK: - 7. 共享元素页面转场（matchedGeometryEffect）

/// 通用「网格 → 详情」共享元素转场容器。
/// 宿主只需提供 items、网格卡片构造器和详情构造器，命名空间与选中态由本组件管理。
struct MotionSharedElementGrid<Item: Identifiable, Card: View, Detail: View>: View {
    let items: [Item]
    let columns: Int
    let card: (Item) -> Card
    let detail: (Item) -> Detail

    @Namespace private var namespace
    @State private var selectedID: Item.ID?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    init(items: [Item],
         columns: Int = 2,
         @ViewBuilder card: @escaping (Item) -> Card,
         @ViewBuilder detail: @escaping (Item) -> Detail) {
        self.items = items
        self.columns = max(1, columns)
        self.card = card
        self.detail = detail
    }

    var body: some View {
        ZStack(alignment: .topTrailing) {
            gridLayer
            if let selectedID, let selected = item(for: selectedID) {
                detailLayer(selected)
            }
        }
    }

    /// 网格层：卡片保留在层级中仅隐藏透明度，保证 matchedGeometryEffect 有稳定的源。
    private var gridLayer: some View {
        LazyVGrid(columns: gridColumns, spacing: 12) {
            ForEach(items) { item in
                card(item)
                    .matchedGeometryEffect(id: item.id, in: namespace)
                    .opacity(selectedID == item.id ? 0 : 1)
                    .allowsHitTesting(selectedID != item.id)
                    .contentShape(Rectangle())
                    .onTapGesture {
                        MotionHaptics.impact(.light)
                        withAnimation(sharedAnimation) {
                            selectedID = item.id
                        }
                    }
            }
        }
    }

    /// 详情层：半透明遮罩 + 共享元素卡片 + 关闭按钮。
    @ViewBuilder
    private func detailLayer(_ item: Item) -> some View {
        ZStack(alignment: .topTrailing) {
            Color.black.opacity(0.42)
                .ignoresSafeArea()
                .onTapGesture { close() }

            detail(item)
                .matchedGeometryEffect(id: item.id, in: namespace)
                .frame(maxWidth: 420)
                .padding(18)
                .zIndex(1)

            Button(action: close) {
                Image(systemName: "xmark.circle.fill")
                    .font(.title2)
                    .foregroundStyle(.white.opacity(0.92))
            }
            .padding(14)
            .zIndex(2)
        }
        .transition(.opacity)
    }

    private var gridColumns: [GridItem] {
        Array(repeating: GridItem(.flexible(), spacing: 12), count: columns)
    }

    private var sharedAnimation: Animation? {
        reduceMotion ? nil : .spring(response: 0.42, dampingFraction: 0.82)
    }

    private func item(for id: Item.ID) -> Item? {
        items.first { $0.id == id }
    }

    private func close() {
        withAnimation(sharedAnimation) {
            selectedID = nil
        }
    }
}
