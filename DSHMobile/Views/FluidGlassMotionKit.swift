import SwiftUI
import UIKit
import Foundation

// ============================================================================
// FluidGlassMotionKit.swift
// DSHMobile · 液态玻璃 × 手势物理动效（第二轮研究产出）
//
// 复用（不重复造）：
//   - LiquidGlassViews.swift 的 .lgGlassSurface(_:tint:edge:)（内部已做 iOS 26 双保护）
//   - MotionComponents.swift 的 MotionHaptics
// 硬性约束落实：
//   1. 本文件不直接调用 glassEffect 等 iOS 26 API；所有玻璃表面走上述双保护原语。
//      唯一的平台判断也写成 #if compiler(>=6.2) + if #available(iOS 26, *) 双重保护。
//   2. 所有带默认值的构造参数，调用处一律按声明顺序传递。
//   3. 不使用 NSString.replacementString(for:in:offset:template:)，本文件无字符串替换。
//   4. 等宽字体用 UIFont.monospacedSystemFont(ofSize:weight:)。
//   5. 每个 View 的 body 只做小组合，形变逻辑拆到独立 Shape / 子 View，避免类型检查超时。
// 并发：无 ObservableObject、无 Task 闭包改 UI；@State 写入只在手势回调和主线程延迟块中。
// ============================================================================

// MARK: - 1. 流体气泡形状（圆角随位移插值，拖动侧拉长、另一侧收缩）

enum FGBubbleSide: Equatable {
    case leading
    case trailing
}

struct FGFluidBlob: Shape {
    /// -1 ... 1，正值表示向右拖；Shape 可动画，松手时用弹簧回弹。
    var stretch: CGFloat
    var tail: FGBubbleSide = .trailing

    var animatableData: CGFloat {
        get { stretch }
        set { stretch = newValue }
    }

    func path(in rect: CGRect) -> Path {
        let p = max(-1, min(1, stretch))
        let h = rect.height
        let w = rect.width
        let base = min(h * 0.42, 22)

        // 限制在半高内，避免 addArc 半径越界导致路径退化。
        let lead = min(h * 0.5, max(2, base * (1 + 0.38 * p)))
        let trail = min(h * 0.5, max(2, base * (1 - 0.26 * p)))
        let leftR = (tail == .trailing) ? lead : trail
        let rightR = (tail == .trailing) ? trail : lead

        let dw = w * (1 - 0.06 * abs(p))
        let x = rect.midX - dw / 2
        let y = rect.minY

        var path = Path()
        path.move(to: CGPoint(x: x + leftR, y: y))
        path.addLine(to: CGPoint(x: x + dw - rightR, y: y))
        path.addArc(tangent1End: CGPoint(x: x + dw, y: y),
                    tangent2End: CGPoint(x: x + dw, y: y + rightR),
                    radius: rightR)
        path.addLine(to: CGPoint(x: x + dw, y: y + h - rightR))
        path.addArc(tangent1End: CGPoint(x: x + dw, y: y + h),
                    tangent2End: CGPoint(x: x + dw - rightR, y: y + h),
                    radius: rightR)
        path.addLine(to: CGPoint(x: x + leftR, y: y + h))
        path.addArc(tangent1End: CGPoint(x: x, y: y + h),
                    tangent2End: CGPoint(x: x, y: y + h - leftR),
                    radius: leftR)
        path.addLine(to: CGPoint(x: x, y: y + leftR))
        path.addArc(tangent1End: CGPoint(x: x, y: y),
                    tangent2End: CGPoint(x: x + leftR, y: y),
                    radius: leftR)
        path.closeSubpath()
        return path
    }
}

// MARK: - 2. 流体弹性消息气泡（拖动 → 形变 → 越过阈值触发回复）

struct FGFluidBubble<Content: View>: View {
    let side: FGBubbleSide
    let threshold: CGFloat
    let replyLabel: String
    let onReply: () -> Void
    let content: Content

    @State private var dragX: CGFloat = 0
    @State private var armed = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    init(side: FGBubbleSide = .trailing,
         threshold: CGFloat = 92,
         replyLabel: String = "回复",
         onReply: @escaping () -> Void,
         @ViewBuilder content: () -> Content) {
        self.side = side
        self.threshold = threshold
        self.replyLabel = replyLabel
        self.onReply = onReply
        self.content = content()
    }

    var body: some View {
        ZStack {
            replyLayer
            bubbleLayer
        }
        .gesture(dragGesture)
    }

    private var progress: CGFloat {
        guard !reduceMotion, threshold > 0 else { return 0 }
        return max(-1, min(1, dragX / threshold))
    }

    @ViewBuilder
    private var replyLayer: some View {
        HStack(spacing: 6) {
            Image(systemName: "arrowshape.turn.up.left.fill")
            Text(replyLabel)
        }
        .font(.caption.weight(.semibold))
        .foregroundStyle(Color.white)
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(Capsule().fill(Color.accentColor.opacity(0.88)))
        .opacity(min(1, abs(progress)))
        .frame(maxWidth: .infinity,
               alignment: (dragX >= 0) ? Alignment.leading : Alignment.trailing)
    }

    private var bubbleLayer: some View {
        let blob = FGFluidBlob(stretch: progress, tail: side)
        let tint: Color? = (side == .trailing) ? Color.blue.opacity(0.30) : nil
        return content
            .font(.subheadline)
            .foregroundStyle(side == .trailing ? Color.white : Color.primary)
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
            // 参数顺序：shape → tint → edge（与声明一致）
            .lgGlassSurface(blob, tint: tint, edge: false)
            .background { blob.fill(fillGradient) }
            .overlay {
                blob.stroke(Color.white.opacity(0.26), lineWidth: 0.7)
                    .allowsHitTesting(false)
            }
            .offset(x: reduceMotion ? 0 : dragX)
            .scaleEffect(1 - 0.025 * abs(progress))
            .shadow(color: Color.black.opacity(0.10), radius: 8, y: 3)
            .contentShape(blob)
    }

    private var fillGradient: LinearGradient {
        let colors: [Color] = (side == .trailing)
            ? [Color.blue.opacity(0.92), Color.indigo.opacity(0.78)]
            : [Color.white.opacity(0.92), Color.gray.opacity(0.25)]
        return LinearGradient(colors: colors, startPoint: .topLeading, endPoint: .bottomTrailing)
    }

    private var dragGesture: some Gesture {
        // 捕获局部 binding / 值，避免逃逸闭包持有整个 View。
        let x = $dragX
        let armedState = $armed
        let limit = threshold
        let enabled = !reduceMotion
        let handler = onReply
        return DragGesture(minimumDistance: 8)
            .onChanged { value in
                guard enabled else { return }
                let raw = value.translation.width
                x.wrappedValue = max(-limit, min(limit, raw))
                let now = abs(raw) >= limit
                if now != armedState.wrappedValue {
                    armedState.wrappedValue = now
                    MotionHaptics.selection()
                }
            }
            .onEnded { value in
                let predicted = value.predictedEndTranslation.width
                let raw = value.translation.width
                let final = abs(predicted) > abs(raw) ? predicted : raw
                armedState.wrappedValue = false
                if enabled && abs(final) >= limit {
                    withAnimation(nil) { x.wrappedValue = 0 }
                    MotionHaptics.impact(.medium)
                    handler()
                } else {
                    let animation: Animation? = enabled
                        ? .spring(response: 0.34, dampingFraction: 0.58)
                        : nil
                    withAnimation(animation) { x.wrappedValue = 0 }
                }
            }
    }
}

// MARK: - 3. 可拖拽折叠的回答卡片（把手拖拽 + 点按切换 + 弹簧收尾）

struct FGFoldableAnswerCard<Content: View>: View {
    let title: String
    let subtitle: String
    let content: Content

    @State private var expanded: Bool
    @State private var pull: CGFloat = 0
    @State private var origin: CGFloat = 0
    @State private var tracking = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    init(title: String,
         subtitle: String = "",
         expanded: Bool = true,
         @ViewBuilder content: () -> Content) {
        self.title = title
        self.subtitle = subtitle
        self.content = content()
        _expanded = State(initialValue: expanded)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            headerArea
            if expanded { detailArea }
        }
        .padding(16)
        // 参数顺序：shape → tint → edge
        .lgGlassSurface(RoundedRectangle(cornerRadius: 20), tint: nil, edge: true)
        .offset(y: reduceMotion ? 0 : pull)
    }

    private var headerArea: some View {
        VStack(spacing: 8) {
            Capsule()
                .fill(Color.white.opacity(0.45))
                .frame(width: 38, height: 5)
            HStack(spacing: 8) {
                Image(systemName: "sparkles.rectangle.stack")
                    .foregroundStyle(Color.blue)
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).font(.subheadline.weight(.semibold))
                    if !subtitle.isEmpty {
                        Text(subtitle).font(.caption2).foregroundStyle(Color.secondary)
                    }
                }
                Spacer(minLength: 4)
                Image(systemName: "chevron.down")
                    .font(.caption.weight(.bold))
                    .foregroundStyle(Color.secondary)
                    .rotationEffect(.degrees(expanded ? 180 : 0))
            }
        }
        .contentShape(Rectangle())
        .onTapGesture { toggle() }
        .gesture(handleDrag)
    }

    private var detailArea: some View {
        VStack(alignment: .leading, spacing: 8) {
            Divider().opacity(0.5)
            content
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.top, 12)
        .transition(.move(edge: .top).combined(with: .opacity))
    }

    private func toggle() {
        let animation: Animation? = reduceMotion
            ? nil
            : .spring(response: 0.38, dampingFraction: 0.78)
        withAnimation(animation) { expanded.toggle() }
        MotionHaptics.impact(.light)
    }

    private var handleDrag: some Gesture {
        let p = $pull
        let e = $expanded
        let originState = $origin
        let trackingState = $tracking
        let enabled = !reduceMotion
        return DragGesture(minimumDistance: 10)
            .onChanged { value in
                guard enabled else { return }
                if !trackingState.wrappedValue {
                    trackingState.wrappedValue = true
                    originState.wrappedValue = p.wrappedValue
                }
                p.wrappedValue = max(-40, min(64, originState.wrappedValue + value.translation.height))
            }
            .onEnded { value in
                trackingState.wrappedValue = false
                let predicted = value.predictedEndTranslation.height
                let raw = value.translation.height
                let delta = abs(predicted) > abs(raw) ? predicted : raw
                let animation: Animation? = enabled
                    ? .interactiveSpring(response: 0.30, dampingFraction: 0.74)
                    : nil
                withAnimation(animation) {
                    if delta > 28 { e.wrappedValue = false }
                    else if delta < -28 { e.wrappedValue = true }
                    p.wrappedValue = 0
                }
                if abs(delta) > 28 { MotionHaptics.impact(.soft) }
            }
    }
}

// MARK: - 4. 物理手感开关（旋钮跟手拉伸 + 越过中点切换）

struct FGPhysicsToggle: View {
    let title: String
    @Binding var isOn: Bool

    @State private var drag: CGFloat = 0
    @State private var dragging = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private let trackWidth: CGFloat = 62
    private let trackHeight: CGFloat = 34
    private let knobSize: CGFloat = 28

    init(title: String = "", isOn: Binding<Bool>) {
        self.title = title
        self._isOn = isOn
    }

    var body: some View {
        HStack(spacing: 12) {
            track
            if !title.isEmpty {
                Text(title).font(.subheadline)
            }
            Spacer(minLength: 0)
            Text(isOn ? "开" : "关")
                .font(.caption2)
                .foregroundStyle(Color.secondary)
        }
        .contentShape(Rectangle())
        .onTapGesture { flip() }
    }

    private var progress: CGFloat {
        let base: CGFloat = isOn ? 1 : 0
        let extra = max(-1, min(1, drag / 48))
        return max(0, min(1, base + extra))
    }

    private var track: some View {
        let p = progress
        let travel = trackWidth - knobSize - 8
        return ZStack(alignment: .leading) {
            Capsule()
                .fill(Color.accentColor.opacity(isOn ? 0.55 : 0.16))
            Capsule()
                .stroke(Color.white.opacity(0.28), lineWidth: 0.6)
            Circle()
                .fill(knobGradient)
                .frame(width: knobSize, height: knobSize)
                .shadow(color: Color.black.opacity(0.18), radius: dragging ? 6 : 3, y: 2)
                .offset(x: 4 + travel * p)
                .scaleEffect(x: dragging ? 1.22 : 1, y: dragging ? 0.86 : 1)
        }
        .frame(width: trackWidth, height: trackHeight)
        // 参数顺序：shape → tint → edge
        .lgGlassSurface(Capsule(), tint: nil, edge: false)
        .gesture(knobDrag)
    }

    private var knobGradient: LinearGradient {
        let colors: [Color] = [Color.white, Color.white.opacity(0.62)]
        return LinearGradient(colors: colors, startPoint: .topLeading, endPoint: .bottomTrailing)
    }

    private func flip() {
        let animation: Animation? = reduceMotion
            ? nil
            : .interactiveSpring(response: 0.30, dampingFraction: 0.66)
        withAnimation(animation) { isOn.toggle() }
        MotionHaptics.selection()
    }

    private var knobDrag: some Gesture {
        let d = $drag
        let draggingState = $dragging
        let on = $isOn
        let enabled = !reduceMotion
        let wasOn = isOn
        return DragGesture(minimumDistance: 2)
            .onChanged { value in
                guard enabled else { return }
                draggingState.wrappedValue = true
                d.wrappedValue = value.translation.width
            }
            .onEnded { value in
                draggingState.wrappedValue = false
                let predicted = value.predictedEndTranslation.width
                let raw = value.translation.width
                let delta = abs(predicted) > abs(raw) ? predicted : raw
                let extra = Double(max(-1, min(1, value.translation.width / 48)))
                let current = (wasOn ? 1.0 : 0.0) + extra
                let target = current > 0.5 || delta > 24
                let animation: Animation? = enabled
                    ? .interactiveSpring(response: 0.30, dampingFraction: 0.66)
                    : nil
                withAnimation(animation) {
                    on.wrappedValue = target
                    d.wrappedValue = 0
                }
                if target != wasOn { MotionHaptics.selection() }
            }
    }
}

// MARK: - 5. 打字机 + 粒子收束（Animatable 插值，无 Timer / 无 Task）

struct FGTypewriterParticleText: View {
    let text: String
    let duration: Double
    let particleCount: Int

    @State private var progress: Double = 0
    @State private var burst = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    init(text: String, duration: Double = 2.0, particleCount: Int = 8) {
        self.text = text
        self.duration = duration
        self.particleCount = particleCount
    }

    var body: some View {
        ZStack {
            FGTypewriterGlyph(text: text, progress: progress)
            if burst {
                FGParticleBurst(count: particleCount)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .onAppear {
            let span = max(0.1, duration)
            guard !reduceMotion else {
                progress = 1
                burst = true
                return
            }
            withAnimation(.linear(duration: span)) { progress = 1 }
            // 只捕获 binding，不捕获 self；主线程回调改 @State。
            let burstBinding = $burst
            DispatchQueue.main.asyncAfter(deadline: .now() + span + 0.06) {
                withAnimation(.spring(response: 0.45, dampingFraction: 0.62)) {
                    burstBinding.wrappedValue = true
                }
                MotionHaptics.notify(.success)
            }
        }
    }
}

/// 用 Animatable 的 Double 直接驱动可见字数；父级 withAnimation 即可逐帧插值。
private struct FGTypewriterGlyph: View, Animatable {
    let text: String
    var progress: Double

    var animatableData: Double {
        get { progress }
        set { progress = newValue }
    }

    var body: some View {
        let chars = Array(text)
        let count = max(0, min(chars.count, Int(Double(chars.count) * progress)))
        return HStack(spacing: 1) {
            Text(String(Array(chars.prefix(count))))
                // 约束 4：等宽字体用 monospacedSystemFont(ofSize:weight:)
                .font(Font(UIFont.monospacedSystemFont(ofSize: 14, weight: .regular)))
                .foregroundStyle(Color.primary)
            if progress < 0.999 {
                Rectangle()
                    .fill(Color.accentColor)
                    .frame(width: 2, height: 16)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// 固定 8 枚小圆的单次爆散；spread 到 1 后透明度归零，无逐帧 Timer。
private struct FGParticleBurst: View {
    let count: Int
    @State private var spread: CGFloat = 0

    var body: some View {
        ZStack {
            ForEach(0..<max(1, count), id: \.self) { i in
                Circle()
                    .fill(Color.accentColor.opacity(0.8))
                    .frame(width: 5, height: 5)
                    .offset(offset(for: i, spread: spread))
                    .opacity(Double(1 - spread))
            }
        }
        .allowsHitTesting(false)
        .onAppear {
            withAnimation(.easeOut(duration: 0.55)) { spread = 1 }
        }
    }

    private func offset(for i: Int, spread: CGFloat) -> CGSize {
        let angle = Double(i) / Double(max(1, count)) * 2.0 * Double.pi
        return CGSize(width: CGFloat(cos(angle)) * 32 * spread,
                      height: CGFloat(sin(angle)) * 20 * spread)
    }
}

// MARK: - 6. 手势驱动侧滑抽屉（边缘起手 + 阻尼弹簧 + 内容缩放）

struct FGGlassDrawer<Panel: View, Content: View>: View {
    @Binding var isOpen: Bool
    let panel: Panel
    let content: Content

    @State private var progress: CGFloat = 0
    @State private var origin: CGFloat = 0
    @State private var tracking = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    init(isOpen: Binding<Bool>,
         @ViewBuilder panel: () -> Panel,
         @ViewBuilder content: () -> Content) {
        self._isOpen = isOpen
        self.panel = panel()
        self.content = content()
    }

    var body: some View {
        GeometryReader { geo in
            let width = min(320, geo.size.width * 0.82)
            ZStack(alignment: .leading) {
                content
                    .scaleEffect(reduceMotion ? 1 : 1 - 0.06 * progress)
                    .offset(x: reduceMotion ? 0 : 52 * progress)
                if progress > 0.001 {
                    Color.black.opacity(0.34 * Double(progress))
                        .ignoresSafeArea()
                        .onTapGesture { setOpen(false) }
                }
                panel
                    .frame(width: width)
                    .frame(maxHeight: .infinity)
                    .offset(x: -width * (1 - progress))
                    // 参数顺序：shape → tint → edge
                    .lgGlassSurface(RoundedRectangle(cornerRadius: 24), tint: nil, edge: true)
            }
            .clipped()
            .gesture(dragGesture(width: width))
        }
        .onChange(of: isOpen) { _, newValue in
            animate(to: newValue ? 1 : 0)
        }
    }

    private func animate(to value: CGFloat) {
        let animation: Animation? = reduceMotion
            ? nil
            : .interactiveSpring(response: 0.34, dampingFraction: 0.80)
        withAnimation(animation) { progress = value }
    }

    private func setOpen(_ value: Bool) {
        isOpen = value
        animate(to: value ? 1 : 0)
    }

    private func dragGesture(width: CGFloat) -> some Gesture {
        let p = $progress
        let originState = $origin
        let trackingState = $tracking
        let openState = $isOpen
        let enabled = !reduceMotion
        let w = max(1, width)
        return DragGesture(minimumDistance: 14)
            .onChanged { value in
                guard enabled else { return }
                // 关闭态只认屏幕左缘 28pt 起手，避免抢走列表滚动 / 系统返回手势。
                if value.startLocation.x > 28 && p.wrappedValue <= 0.001 { return }
                if !trackingState.wrappedValue {
                    trackingState.wrappedValue = true
                    originState.wrappedValue = p.wrappedValue
                }
                p.wrappedValue = max(0, min(1, originState.wrappedValue + value.translation.width / w))
            }
            .onEnded { value in
                trackingState.wrappedValue = false
                let predicted = value.predictedEndTranslation.width
                let raw = value.translation.width
                let delta = abs(predicted) > abs(raw) ? predicted : raw
                let wasOpen = p.wrappedValue > 0.5
                let target = p.wrappedValue > 0.45 || delta > 60
                openState.wrappedValue = target
                let animation: Animation? = enabled
                    ? .interactiveSpring(response: 0.34, dampingFraction: 0.78)
                    : nil
                withAnimation(animation) { p.wrappedValue = target ? 1 : 0 }
                if wasOpen != target { MotionHaptics.impact(.soft) }
            }
    }
}

// MARK: - 7. 能力标记（双保护示例，供宿主展示当前是玻璃还是降级材质）

@ViewBuilder
func FGCapabilityBadge() -> some View {
    let label: String = {
        #if compiler(>=6.2)
        if #available(iOS 26.0, *) { return "液态玻璃 · iOS 26" }
        return "毛玻璃降级 · iOS 17/18"
        #else
        return "毛玻璃降级 · 旧 SDK 编译"
        #endif
    }()
    Text(label)
        .font(.caption2.weight(.semibold))
        .foregroundStyle(Color.blue)
        .padding(.horizontal, 10)
        .padding(.vertical, 5)
        .background(Capsule().fill(Color.blue.opacity(0.12)))
}
