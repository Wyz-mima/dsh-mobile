import SwiftUI

// ============================================================================
// LiquidGlassViews.swift
// DSHMobile · iOS 17+ 兼容的「液态玻璃 + 交互动效」可复用组件
//
// 设计原则：
// 1. 所有 iOS 26 API 同时受「编译期 #if compiler(>=6.2)」和「运行期 #available(iOS 26)」双重保护。
//    macos-15 CI 自带 Xcode 16.4 / Swift 6.1，编译器不认识 Glass 等符号，
//    编译期分支会整体消失，不会出现 "cannot find 'glassEffect' in scope"。
// 2. 只用 SwiftUI / Foundation，无 SPM 依赖，无 @StateObject，无 Task 闭包改 UI，
//    天然规避 Swift 6 主线程隔离编译错误。
// 3. 全部动效尊重 @Environment(\.accessibilityReduceMotion)。
// ============================================================================

// MARK: - 0. 能力探测（单一真相源）

enum LGCapability {
    /// 仅当「用 Xcode 26+（Swift 6.2+）编译」且「设备运行 iOS 26+」时为 true。
    /// 可用于业务侧决定是否展示提示、是否走额外布局。
    static var liquidGlass: Bool {
        #if compiler(>=6.2)
        if #available(iOS 26.0, *) { return true }
        return false
        #else
        return false
        #endif
    }
}

// MARK: - 1. 自适应玻璃表面（核心原语）

/// 一行把任意视图变成「iOS 26 液态玻璃 / iOS 17 毛玻璃」表面。
@MainActor
struct GlassSurface<S: Shape>: ViewModifier {
    let shape: S
    var tint: Color? = nil
    var showsEdge: Bool = true

    func body(content: Content) -> some View {
        Group {
            #if compiler(>=6.2)
            if #available(iOS 26.0, *) {
                content.glassEffect(lgGlass, in: shape)
            } else {
                legacy(content)
            }
            #else
            legacy(content)
            #endif
        }
    }

    #if compiler(>=6.2)
    @available(iOS 26.0, *)
    private var lgGlass: Glass {
        if let tint { return Glass.regular.tint(tint) }
        return .regular
    }
    #endif

    @ViewBuilder
    private func legacy(_ content: Content) -> some View {
        content
            .background(.ultraThinMaterial, in: shape)
            .overlay {
                if showsEdge {
                    shape.stroke(.white.opacity(0.15), lineWidth: 0.5)
                        .allowsHitTesting(false)
                }
            }
    }
}

extension View {
    func lgGlassSurface<S: Shape>(
        _ shape: S = Capsule(),
        tint: Color? = nil,
        edge: Bool = true
    ) -> some View {
        modifier(GlassSurface(shape: shape, tint: tint, showsEdge: edge))
    }
}

// MARK: - 2. 玻璃效果容器（让多个玻璃形状互相融合 / 形变）

@MainActor
struct LGGlassGroup: ViewModifier {
    var spacing: CGFloat = 8

    func body(content: Content) -> some View {
        Group {
            #if compiler(>=6.2)
            if #available(iOS 26.0, *) {
                GlassEffectContainer(spacing: spacing) { content }
            } else {
                content
            }
            #else
            content
            #endif
        }
    }
}

extension View {
    func lgGlassGroup(spacing: CGFloat = 8) -> some View {
        modifier(LGGlassGroup(spacing: spacing))
    }
}

// MARK: - 3. 玻璃身份（跨容器形变时保持同一个形状身份）

@MainActor
struct LGGlassIdentity<ID: Hashable & Sendable>: ViewModifier {
    let id: ID
    let namespace: Namespace.ID

    func body(content: Content) -> some View {
        Group {
            #if compiler(>=6.2)
            if #available(iOS 26.0, *) {
                content.glassEffectID(id, in: namespace)
            } else {
                content
            }
            #else
            content
            #endif
        }
    }
}

// MARK: - 4. 带弹簧滑动指示器的玻璃 chip 条

/// 替代 ContentView 里手写的 chip()：选中态有一枚用 matchedGeometryEffect 驱动的
/// 滑动胶囊，iOS 17 上同样生效；外层挂 LGGlassGroup，iOS 26 上玻璃形状可融合。
struct LGSlidingChips<Item: Hashable & Sendable>: View {
    let items: [Item]
    let title: (Item) -> String
    @Binding var selection: Item
    var tint: Color = .blue
    @Namespace private var namespace

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(items, id: \.self) { item in
                    chip(item)
                }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 8)
        }
        .modifier(LGGlassGroup(spacing: 8))
    }

    @ViewBuilder
    private func chip(_ item: Item) -> some View {
        let selected = item == selection

        Button {
            withAnimation(.spring(response: 0.35, dampingFraction: 0.72)) {
                selection = item
            }
        } label: {
            Text(title(item))
                .font(.caption)
                .fontWeight(selected ? .bold : .regular)
                .foregroundStyle(selected ? .white : .secondary)
                .padding(.horizontal, 14)
                .padding(.vertical, 7)
                .background {
                    if selected {
                        Capsule()
                            .fill(LinearGradient(
                                colors: [tint, tint.opacity(0.55)],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing))
                            .matchedGeometryEffect(id: "lg_chip_selection", in: namespace)
                    } else {
                        Capsule().fill(.ultraThinMaterial)
                    }
                }
                .overlay {
                    Capsule().stroke(.white.opacity(0.15), lineWidth: 0.5)
                }
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .modifier(LGGlassIdentity(id: item, namespace: namespace))
    }
}

// MARK: - 5. 弹簧按钮样式（iOS 17 降级路径用）

struct LGSpringButtonStyle: ButtonStyle {
    var pressedScale: CGFloat = 0.9

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? pressedScale : 1)
            .animation(.spring(response: 0.30, dampingFraction: 0.52),
                       value: configuration.isPressed)
    }
}

// MARK: - 6. 玻璃图标按钮（发送 / 停止 / 工具栏图标）

/// icon 自行决定尺寸与 SF Symbol，例如
/// LGGlassIconButton(action: send) { Image(systemName: "arrow.up.circle.fill").font(.system(size: 30)) }
struct LGGlassIconButton<Icon: View>: View {
    let action: () -> Void
    let icon: Icon
    var tint: Color = .blue
    var prominent: Bool = false
    var disabled: Bool = false
    var accessibilityLabel: String = ""

    var body: some View {
        Group {
            #if compiler(>=6.2)
            if #available(iOS 26.0, *) {
                if prominent {
                    Button(action: action) { icon }
                        .buttonStyle(.glassProminent)
                } else {
                    Button(action: action) { icon }
                        .buttonStyle(.glass)
                }
            } else {
                fallback
            }
            #else
            fallback
            #endif
        }
        .disabled(disabled)
        .accessibilityLabel(accessibilityLabel)
    }

    @ViewBuilder
    private var fallback: some View {
        Button(action: action) {
            icon.lgGlassSurface(Capsule(), tint: tint)
        }
        .buttonStyle(LGSpringButtonStyle())
    }
}

// MARK: - 7. 消息气泡入场动效

/// 新气泡出现时做一次位移 + 轻微缩放 + 淡入；流式消息与「减少动态效果」下自动静置。
struct LGBubbleEntrance: ViewModifier {
    var enabled: Bool = true
    @State private var appeared = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var settled: Bool { appeared || !enabled || reduceMotion }

    func body(content: Content) -> some View {
        content
            .opacity(settled ? 1 : 0)
            .offset(y: settled ? 0 : 12)
            .scaleEffect(settled ? 1 : 0.96, anchor: .bottom)
            .onAppear {
                guard enabled, !reduceMotion else {
                    appeared = true
                    return
                }
                withAnimation(.spring(response: 0.42, dampingFraction: 0.78).delay(0.03)) {
                    appeared = true
                }
            }
    }
}

extension View {
    func lgBubbleEntrance(enabled: Bool = true) -> some View {
        modifier(LGBubbleEntrance(enabled: enabled))
    }
}

// MARK: - 8. 流式打字 / 思考脉冲点

/// 替代原 ProgressView：三个错相脉冲圆点，流式文本增长时持续跳动，
/// isActive = false 或「减少动态效果」时停止并隐藏。
struct LGThinkingDots: View {
    var isActive: Bool = true
    var tint: Color = .secondary
    @State private var pulsing = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        HStack(spacing: 4) {
            ForEach(0..<3, id: \.self) { i in
                Circle()
                    .frame(width: 6, height: 6)
                    .foregroundStyle(tint)
                    .scaleEffect(pulsing ? 1.35 : 0.75)
                    .opacity(pulsing ? 1 : 0.4)
                    .animation(dotAnimation(i), value: pulsing)
            }
        }
        .opacity(isActive ? 1 : 0)
        .accessibilityLabel("生成中")
        .onAppear { pulsing = isActive && !reduceMotion }
        .onChange(of: isActive) { _, newValue in
            pulsing = newValue && !reduceMotion
        }
    }

    private func dotAnimation(_ index: Int) -> Animation? {
        guard !reduceMotion else { return nil }
        return .easeInOut(duration: 0.36)
            .repeatForever(autoreverses: true)
            .delay(Double(index) * 0.12)
    }
}

// MARK: - 9. 输入框聚焦呼吸光晕

/// 给 TextEditor 背后加一层随聚焦状态出现、缓慢呼吸的柔光。
struct LGFocusGlow: ViewModifier {
    var isActive: Bool
    var color: Color = .blue
    var cornerRadius: CGFloat = 14
    @State private var breathing = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var glowAnimation: Animation? {
        guard !reduceMotion else { return nil }
        return .easeInOut(duration: 1.1).repeatForever(autoreverses: true)
    }

    func body(content: Content) -> some View {
        content
            .background {
                if isActive {
                    RoundedRectangle(cornerRadius: cornerRadius)
                        .fill(color.opacity(0.22))
                        .blur(radius: 10)
                        .scaleEffect(breathing ? 1.06 : 0.96)
                        .opacity(breathing ? 0.9 : 0.45)
                        .animation(glowAnimation, value: breathing)
                        .allowsHitTesting(false)
                        .transition(.opacity)
                }
            }
            .onAppear { breathing = isActive && !reduceMotion }
            .onChange(of: isActive) { _, newValue in
                breathing = newValue && !reduceMotion
            }
    }
}

extension View {
    func lgFocusGlow(isActive: Bool, color: Color = .blue, cornerRadius: CGFloat = 14) -> some View {
        modifier(LGFocusGlow(isActive: isActive, color: color, cornerRadius: cornerRadius))
    }
}

// MARK: - 10. 手势驱动的可拖拽面板

/// 拖顶部把手调节高度，松手有 interactiveSpring 回弹；可作为附件预览、工具面板。
struct LGDraggablePanel<Content: View>: View {
    var minHeight: CGFloat = 110
    var maxHeight: CGFloat = 380
    @State private var height: CGFloat
    @State private var dragOrigin: CGFloat? = nil
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let content: Content

    init(minHeight: CGFloat = 110, maxHeight: CGFloat = 380,
         @ViewBuilder content: () -> Content) {
        self.minHeight = minHeight
        self.maxHeight = maxHeight
        self.content = content()
        _height = State(initialValue: min(maxHeight, max(minHeight, 200)))
    }

    private var panelAnimation: Animation? {
        reduceMotion ? nil : .interactiveSpring(response: 0.3, dampingFraction: 0.82)
    }

    var body: some View {
        VStack(spacing: 4) {
            Capsule()
                .fill(.white.opacity(0.35))
                .frame(width: 40, height: 5)
                .frame(height: 22)
                .contentShape(Rectangle())
                .gesture(
                    DragGesture(minimumDistance: 0)
                        .onChanged { value in
                            let start = dragOrigin ?? height
                            dragOrigin = start
                            height = min(maxHeight, max(minHeight, start - value.translation.height))
                        }
                        .onEnded { _ in dragOrigin = nil }
                )
            content
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .frame(height: height)
        .lgGlassSurface(RoundedRectangle(cornerRadius: 20), edge: true)
        .animation(panelAnimation, value: height)
    }
}

// MARK: - 11. 边缘侧滑触发（sheet 内返回会话等）

/// 注意：不要直接套在 NavigationStack 的根视图上，避免与系统交互式 pop 手势冲突；
/// 推荐用在 modal sheet 上，edge 只认屏幕左缘 28pt 起的手势。
struct LGEdgeSwipe: ViewModifier {
    var action: () -> Void
    var threshold: CGFloat = 80
    @State private var offset: CGFloat = 0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        content
            .offset(x: offset)
            .gesture(
                DragGesture(minimumDistance: 16)
                    .onChanged { value in
                        guard value.startLocation.x <= 28, value.translation.width > 0 else { return }
                        offset = min(96, value.translation.width)
                    }
                    .onEnded { value in
                        let shouldFire = value.translation.width > threshold &&
                            value.predictedEndTranslation.width > threshold + 20
                        withAnimation(
                            reduceMotion ? nil : .interactiveSpring(response: 0.26, dampingFraction: 0.85)
                        ) {
                            offset = 0
                        }
                        if shouldFire { action() }
                    }
            )
    }
}

extension View {
    func lgEdgeSwipeBack(threshold: CGFloat = 80, action: @escaping () -> Void) -> some View {
        modifier(LGEdgeSwipe(action: action, threshold: threshold))
    }
}
