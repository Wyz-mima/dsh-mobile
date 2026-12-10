import SwiftUI

/// 视差画廊主视图。无参构造，可直接 .sheet { ParallaxGalleryView() } 接入。
struct ParallaxGalleryView: View {
    @StateObject private var core = ParallaxGalleryCore()

    @State private var dragOffset: CGSize = .zero
    @State private var isDragging = false
    @State private var isThrowing = false
    @State private var thrownCard: GalleryCard?
    @State private var throwOffset: CGSize = .zero
    @State private var throwDirection: CGFloat = 1
    @State private var showLiked = false

    var body: some View {
        NavigationStack {
            GeometryReader { geo in
                let cardW = min(geo.size.width - 48, 340,
                                max(190, (geo.size.height - 310) / 1.3))
                ZStack {
                    backgroundLayer(width: geo.size.width)
                    VStack(spacing: 12) {
                        statsBar
                        cardStackArea(width: cardW)
                        actionRow
                        likePileButton
                        resetButton
                        Spacer(minLength: 0)
                    }
                    .padding(.horizontal, 20).padding(.top, 8)
                    if let card = thrownCard { flyingCard(card, width: cardW) }
                }
            }
            .navigationTitle("视差画廊")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { toolbarContent }
            .sheet(isPresented: $showLiked) { likedSheet }
        }
    }

    // MARK: - 背景视差层（最慢）
    private func backgroundLayer(width: CGFloat) -> some View {
        let theme = core.currentTheme
        return ZStack {
            LinearGradient(colors: [theme.topColor.opacity(0.32),
                                    theme.bottomColor.opacity(0.20),
                                    Color(uiColor: .systemBackground)],
                           startPoint: .top, endPoint: .bottom)
            Circle().fill(theme.topColor.opacity(0.20))
                .frame(width: 280, height: 280)
                .offset(x: -width * 0.30 + dragOffset.width * 0.10,
                        y: -170 + dragOffset.height * 0.06)
                .blur(radius: 14)
            Circle().fill(theme.accent.opacity(0.16))
                .frame(width: 220, height: 220)
                .offset(x: width * 0.28 + dragOffset.width * 0.16,
                        y: 240 + dragOffset.height * 0.10)
                .blur(radius: 12)
        }
        .ignoresSafeArea()
        .animation(isDragging ? nil : Animation.spring(response: 0.5, dampingFraction: 0.75),
                   value: dragOffset)
    }

    // MARK: - 统计
    private var statsBar: some View {
        HStack(spacing: 10) {
            statPill("剩余", value: core.cards.count, color: .blue)
            statPill("已浏览", value: core.viewedCount, color: .orange)
            statPill("已喜欢", value: core.liked.count, color: .pink)
        }
    }

    private func statPill(_ title: String, value: Int, color: Color) -> some View {
        VStack(spacing: 2) {
            Text("\(value)").font(.headline.monospacedDigit()).foregroundStyle(color)
            Text(title).font(.caption2).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity).padding(.vertical, 8)
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 14))
    }

    // MARK: - 卡片堆叠
    private func cardStackArea(width cardW: CGFloat) -> some View {
        let cardH = cardW * 1.30
        return ZStack {
            ForEach(0..<min(3, core.cards.count), id: \.self) { index in
                stackedCard(core.cards[index], index: index, width: cardW, height: cardH)
            }
            if core.cards.isEmpty { emptyDeck(width: cardW, height: cardH) }
        }
        .frame(width: cardW, height: cardH + 24)
        .gesture(cardDragGesture)
    }

    @ViewBuilder
    private func stackedCard(_ card: GalleryCard, index: Int,
                             width: CGFloat, height: CGFloat) -> some View {
        let isTop = index == 0
        let depth = CGFloat(index)
        cardContent(card: card, isTop: isTop)
            .frame(width: width, height: height)
            .background(RoundedRectangle(cornerRadius: 26).fill(core.gradient(for: card)))
            .clipShape(RoundedRectangle(cornerRadius: 26))
            .overlay(RoundedRectangle(cornerRadius: 26).stroke(.white.opacity(0.35), lineWidth: 1))
            .shadow(color: .black.opacity(0.18), radius: 18, x: 0, y: 10)
            .scaleEffect(1 - depth * 0.055)
            .rotation3DEffect(.degrees(Double(isTop ? dragOffset.width / 22 : 0)),
                              axis: (x: 0, y: 1, z: 0))
            .offset(x: isTop ? dragOffset.width : 0,
                    y: isTop ? dragOffset.height : depth * 13)
            .zIndex(Double(10 - index))
            .opacity(isTop ? 1 : 0.92 - Double(index) * 0.16)
            .animation(isDragging ? nil : Animation.spring(response: 0.45, dampingFraction: 0.72),
                       value: dragOffset)
    }

    /// 卡片内三层：背景最慢、内容最快、整卡居中，形成视差。
    @ViewBuilder
    private func cardContent(card: GalleryCard, isTop: Bool) -> some View {
        ZStack {
            LinearGradient(colors: [.white.opacity(0.22), .clear],
                           startPoint: .topLeading, endPoint: .bottomTrailing)
                .offset(x: isTop ? dragOffset.width * 0.12 : 0,
                        y: isTop ? dragOffset.height * 0.10 : 0)
            Color.black.opacity(0.10)
            VStack(spacing: 14) {
                Text(card.emoji).font(.system(size: 76))
                Text(card.title).font(.title2.bold())
                Text(card.subtitle).font(.subheadline).foregroundStyle(.white.opacity(0.88))
            }
            .multilineTextAlignment(.center).foregroundStyle(.white)
            .shadow(color: .black.opacity(0.20), radius: 6, y: 3)
            .offset(x: isTop ? dragOffset.width * 0.34 : 0,
                    y: isTop ? dragOffset.height * 0.24 : 0)
            if isTop { stampView }
        }
    }

    /// 印章用普通 Text + overlay，不用 Canvas。
    @ViewBuilder
    private var stampView: some View {
        let likeO = max(0, min(1, Double((dragOffset.width - 25) / 90)))
        let passO = max(0, min(1, Double((-dragOffset.width - 25) / 90)))
        ZStack {
            stamp("喜 欢", color: .green, angle: -12).opacity(likeO)
            stamp("跳 过", color: .white, angle: 12).opacity(passO)
        }
        .allowsHitTesting(false)
    }

    private func stamp(_ text: String, color: Color, angle: Double) -> some View {
        Text(text).font(.system(size: 32, weight: .heavy)).foregroundStyle(color)
            .rotationEffect(.degrees(angle)).padding(10)
            .overlay(RoundedRectangle(cornerRadius: 12).stroke(color, lineWidth: 3))
    }

    private func emptyDeck(width: CGFloat, height: CGFloat) -> some View {
        VStack(spacing: 12) {
            Text("💫").font(.system(size: 56))
            Text("卡片都看完啦").font(.title3.bold())
            Text("重置后可以从头再浏览一轮").font(.caption).foregroundStyle(.secondary)
            Button("重置卡片") { resetDeck() }
                .buttonStyle(.borderedProminent).tint(core.currentTheme.accent)
        }
        .frame(width: width, height: height)
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 26))
    }

    // MARK: - 操作区
    private var actionRow: some View {
        HStack(spacing: 26) {
            actionButton("跳过", systemImage: "xmark", color: .gray) { swipe(direction: -1) }
            actionButton("撤销", systemImage: "arrow.uturn.backward", color: .blue) { undo() }
            actionButton("喜欢", systemImage: "heart.fill", color: .pink) { swipe(direction: 1) }
        }
        .padding(.top, 2)
    }

    private func actionButton(_ title: String, systemImage: String, color: Color,
                              action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: 4) {
                Image(systemName: systemImage).font(.title2)
                    .frame(width: 50, height: 50)
                    .background(color.opacity(0.15), in: Circle())
                    .foregroundStyle(color)
                Text(title).font(.caption).foregroundStyle(.secondary)
            }
        }
        .buttonStyle(.plain).disabled(core.cards.isEmpty && title != "撤销")
    }

    private var likePileButton: some View {
        Button { showLiked = true } label: {
            HStack(spacing: 10) {
                Image(systemName: "heart.fill").foregroundStyle(.pink)
                Text("已喜欢 \(core.liked.count) 张卡片").font(.subheadline)
                Spacer()
                Text("查看").font(.caption).foregroundStyle(.secondary)
                Image(systemName: "chevron.right").font(.caption).foregroundStyle(.secondary)
            }
            .padding(.horizontal, 14).padding(.vertical, 12)
            .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 16))
        }
        .buttonStyle(.plain)
    }

    private var resetButton: some View {
        Button { resetDeck() } label: {
            Label("重置卡片", systemImage: "arrow.counterclockwise")
                .font(.subheadline).foregroundStyle(core.currentTheme.accent)
        }
        .buttonStyle(.plain)
    }

    // MARK: - 工具栏与已喜欢列表
    @ToolbarContentBuilder
    private var toolbarContent: some ToolbarContent {
        ToolbarItem(placement: .navigationBarLeading) {
            Button { showLiked = true } label: {
                Image(systemName: "heart.fill").foregroundStyle(.pink)
            }
        }
        ToolbarItem(placement: .navigationBarTrailing) {
            Menu {
                Text("主题配色").font(.caption).foregroundStyle(.secondary)
                ForEach(ParallaxGalleryCore.themes, id: \.id) { theme in
                    Button {
                        withAnimation(.spring(response: 0.4, dampingFraction: 0.8)) {
                            core.selectTheme(theme.id)
                        }
                    } label: {
                        Label(theme.name,
                              systemImage: core.themeIndex == theme.id ? "checkmark" : "circle")
                    }
                }
            } label: {
                Image(systemName: "palette").foregroundStyle(core.currentTheme.accent)
            }
        }
    }

    private var likedSheet: some View {
        NavigationStack {
            List {
                if core.liked.isEmpty {
                    VStack(spacing: 8) {
                        Text("💗").font(.largeTitle)
                        Text("还没有喜欢的卡片").foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity).padding(.vertical, 40)
                } else {
                    ForEach(core.liked, id: \.id) { card in
                        HStack(spacing: 14) {
                            Text(card.emoji).font(.largeTitle)
                            VStack(alignment: .leading, spacing: 3) {
                                Text(card.title).font(.headline)
                                Text(card.subtitle).font(.caption).foregroundStyle(.secondary)
                            }
                        }
                        .padding(.vertical, 4)
                    }
                }
            }
            .navigationTitle("已喜欢的卡片")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("完成") { showLiked = false }
                }
            }
        }
    }

    // MARK: - 手势与动作
    private var cardDragGesture: some Gesture {
        DragGesture(minimumDistance: 8)
            .onChanged { value in
                guard !core.cards.isEmpty, !isThrowing else { return }
                isDragging = true
                dragOffset = value.translation
            }
            .onEnded { value in
                guard isDragging else { return }
                isDragging = false
                if value.translation.width > 110 {
                    swipe(direction: 1)
                } else if value.translation.width < -110 {
                    swipe(direction: -1)
                } else {
                    withAnimation(.spring(response: 0.4, dampingFraction: 0.7)) {
                        dragOffset = .zero
                    }
                }
            }
    }

    /// 抽出顶部卡片：先飞出屏幕，再更新牌堆数据。
    private func swipe(direction: CGFloat) {
        guard !isThrowing, let top = core.cards.first else { return }
        isThrowing = true
        thrownCard = top
        throwDirection = direction >= 0 ? 1 : -1
        throwOffset = dragOffset
        isDragging = false
        if direction > 0 { core.likeTopCard() } else { core.passTopCard() }
        dragOffset = .zero
        withAnimation(.easeOut(duration: 0.28)) {
            throwOffset = CGSize(width: direction * 720, height: throwOffset.height - 120)
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.30) {
            thrownCard = nil
            throwOffset = .zero
            isThrowing = false
        }
    }

    private func undo() {
        guard !isThrowing else { return }
        withAnimation(.spring(response: 0.5, dampingFraction: 0.7)) {
            core.undoLast()
            dragOffset = .zero
        }
    }

    private func resetDeck() {
        withAnimation(.spring(response: 0.5, dampingFraction: 0.7)) {
            core.resetCards()
            dragOffset = .zero
            thrownCard = nil
            throwOffset = .zero
            isThrowing = false
        }
    }

    /// 飞出的卡片单独渲染，使用自己的偏移量，不与牌堆拖拽冲突。
    @ViewBuilder
    private func flyingCard(_ card: GalleryCard, width: CGFloat) -> some View {
        cardContent(card: card, isTop: false)
            .frame(width: width, height: width * 1.30)
            .background(RoundedRectangle(cornerRadius: 26).fill(core.gradient(for: card)))
            .clipShape(RoundedRectangle(cornerRadius: 26))
            .shadow(color: .black.opacity(0.22), radius: 22, x: 0, y: 12)
            .rotation3DEffect(.degrees(Double(throwDirection * 16)), axis: (x: 0, y: 1, z: 0))
            .offset(throwOffset)
            .allowsHitTesting(false)
            .zIndex(100)
    }
}
