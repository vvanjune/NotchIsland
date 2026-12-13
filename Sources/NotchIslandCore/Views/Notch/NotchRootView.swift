import AppKit
import SwiftUI
import UniformTypeIdentifiers

@MainActor
public final class IslandViewModel: ObservableObject {
    public static let sneakPeekWingWidth: CGFloat = 132

    @Published public var state: NotchState = .closed
    @Published public var activeTab: NotchTab {
        didSet {
            if oldValue != activeTab {
                tabPresentationID &+= 1
            }
        }
    }
    @Published public var isHoveringIsland = false
    @Published public var isPinnedOpen = false
    @Published public var isEditingText = false
    @Published public var isReorderingTabs = false
    @Published public var isHiddenForFullscreen = false
    @Published public var geometry: NotchGeometry = .fallback
    @Published public private(set) var expandedPresentationID: Int = 0
    @Published public private(set) var compactPresentationID: Int = 0
    @Published public private(set) var tabPresentationID: Int = 0

    public let mediaEngine: UnifiedMediaEngine
    public let shelfManager: FileShelfManager
    public let clipboardManager: ClipboardManager
    public let memoManager: MemoManager
    public let settings: AppSettings

    public var onOpenSettings: (() -> Void)?
    public var onSearchFocusChanged: ((Bool) -> Void)?

    private var hoverOpenTask: Task<Void, Never>?
    private var hoverCloseTask: Task<Void, Never>?

    public init(
        mediaEngine: UnifiedMediaEngine = .shared,
        shelfManager: FileShelfManager = .shared,
        clipboardManager: ClipboardManager = .shared,
        memoManager: MemoManager = .shared,
        settings: AppSettings = .shared
    ) {
        self.mediaEngine = mediaEngine
        self.shelfManager = shelfManager
        self.clipboardManager = clipboardManager
        self.memoManager = memoManager
        self.settings = settings
        self.activeTab = settings.visibleTabs.first ?? .music
    }

    public func syncActiveTabWithEnabledTabs() {
        if !settings.isTabEnabled(activeTab), let fallback = settings.visibleTabs.first {
            activeTab = fallback
        }
    }

    public func open(tab: NotchTab? = nil) {
        hoverCloseTask?.cancel()
        hoverOpenTask?.cancel()
        isHoveringIsland = true
        if let tab {
            activeTab = tab
        } else {
            syncActiveTabWithEnabledTabs()
        }
        mediaEngine.dismissSneakPeek()
        mediaEngine.isExpandedOpen = true
        if state != .open {
            expandedPresentationID &+= 1
        }
        withAnimation(IslandMotion.shellOpen) {
            state = .open
        }
    }

    public func close(force: Bool = false) {
        if !force {
            if isReorderingTabs && NSEvent.pressedMouseButtons == 0 {
                isReorderingTabs = false
            }
            if isPinnedOpen || isEditingText || isReorderingTabs || shelfManager.isInteractionLocked {
                return
            }
        }
        hoverOpenTask?.cancel()
        hoverCloseTask?.cancel()
        isEditingText = false
        isReorderingTabs = false
        mediaEngine.isExpandedOpen = false
        onSearchFocusChanged?(false)
        if state == .open {
            compactPresentationID &+= 1
        }
        withAnimation(IslandMotion.shellClose) {
            state = .closed
        }
    }

    public func toggleOpen() {
        if state == .open {
            isPinnedOpen = false
            close(force: true)
        } else {
            open()
        }
    }

    public func handleGlobalHoverChanged(_ hovering: Bool) {
        isHoveringIsland = hovering
        if hovering {
            hoverCloseTask?.cancel()
            if state == .closed {
                withAnimation(.smooth(duration: 0.28, extraBounce: 0)) {
                    state = .peeking
                }
            }
            // 默认 openOnHover == false（点击展开）；仅在用户主动在设置中开启“悬停自动展开”时才延时打开
            if settings.openOnHover && state != .open {
                hoverOpenTask?.cancel()
                let delay = max(0.05, settings.hoverDelay)
                hoverOpenTask = Task { [weak self] in
                    try? await Task.sleep(for: .seconds(delay))
                    guard !Task.isCancelled, let self else { return }
                    if self.isHoveringIsland && self.state != .open {
                        self.open()
                    }
                }
            }
        } else {
            hoverOpenTask?.cancel()
            if state == .peeking {
                withAnimation(.smooth(duration: 0.28, extraBounce: 0)) {
                    state = .closed
                }
            } else if state == .open {
                hoverCloseTask?.cancel()
                hoverCloseTask = Task { [weak self] in
                    try? await Task.sleep(for: .milliseconds(260))
                    guard !Task.isCancelled, let self else { return }
                    if !self.isHoveringIsland {
                        self.close()
                    }
                }
            }
        }
    }

    @discardableResult
    func handleTopEdgeClick(at point: CGPoint) -> Bool {
        let screen = geometry.screenFrame
        let depth = screen.maxY - point.y
        let floating = !geometry.hasHardwareNotch && settings.nonNotchStyle == .floatingPill
        let edgeHeight: CGFloat = floating && state != .open ? 7 : 2
        guard !isHiddenForFullscreen, depth >= 0, depth <= edgeHeight else { return false }

        // Keep the expanded tab strip and trailing buttons on their normal path.
        let width = state == .open ? min(geometry.centerNotchCutoutWidth, geometry.closedSize.width) : currentIslandSize.width
        guard abs(point.x - screen.midX) <= width / 2 else { return false }
        toggleOpen()
        return true
    }

    public var currentVisibleRectInWindow: CGRect {
        let winSize = geometry.windowSize
        let size = currentIslandSize
        let originX = (winSize.width - size.width) / 2.0
        let topPadding: CGFloat = (!geometry.hasHardwareNotch && settings.nonNotchStyle == .floatingPill && state != .open) ? 6 : 0
        return CGRect(x: originX, y: winSize.height - size.height - topPadding, width: size.width, height: size.height)
    }

    var expandedBottomInset: CGFloat { 16 }

    public var currentIslandSize: CGSize {
        switch state {
        case .open:
            return geometry.openSize
        case .peeking:
            let base = closedDisplaySize
            // 点击展开模式下悬停仅做极克制的微反馈，不改变专辑与底部黑边对齐比例
            let extraW: CGFloat = settings.openOnHover ? 12 : 4
            let extraH: CGFloat = settings.openOnHover ? 3 : 1
            return CGSize(width: base.width + extraW, height: base.height + extraH)
        case .closed:
            return closedDisplaySize
        }
    }

    /// 收起态每侧双翼净宽（严格左右等宽，保证中央物理刘海完全对准屏幕正中心且封面右边距等于底部黑边）
    public var currentCompactWingWidth: CGFloat {
        if mediaEngine.sneakPeekVisible && mediaEngine.snapshot.hasMeaningfulTrack {
            return Self.sneakPeekWingWidth
        }
        let hasLiveMusic = (mediaEngine.snapshot.isPlaying || !mediaEngine.isPlayerIdle) && mediaEngine.snapshot.hasMeaningfulTrack
        if hasLiveMusic {
            return MusicCompactView.compactWingWidth(for: geometry.closedSize.height)
        }
        return 0
    }

    public var closedDisplaySize: CGSize {
        let base = geometry.closedSize
        let wing = currentCompactWingWidth
        if wing > 0 {
            let ears = NotchGeometry.closedTopCornerRadius * 2
            let totalWidth = geometry.compactCenterCutoutWidth + wing * 2 + ears
            return CGSize(width: totalWidth, height: base.height)
        }
        return base
    }
}

public struct NotchRootView: View {
    @ObservedObject public var viewModel: IslandViewModel
    @ObservedObject public var mediaEngine: UnifiedMediaEngine
    @ObservedObject public var settings: AppSettings

    public let shelfManager: FileShelfManager
    public let clipboardManager: ClipboardManager
    public let memoManager: MemoManager

    @Namespace private var albumArtNamespace
    @Namespace private var tabNamespace
    @State private var draggingTab: NotchTab?
    @State private var dragStartIndex: Int = 0
    @State private var dragTargetIndex: Int = 0
    @State private var tabDragOffset: CGFloat = 0
    @State private var dragTabFrames: [CGRect] = []
    @State private var tabFrames: [NotchTab: CGRect] = [:]
    @State private var isPinHovered = false
    @State private var isSettingsHovered = false
    @State private var isCollapseHovered = false

    public init(viewModel: IslandViewModel) {
        self.viewModel = viewModel
        self.mediaEngine = viewModel.mediaEngine
        self.shelfManager = viewModel.shelfManager
        self.clipboardManager = viewModel.clipboardManager
        self.memoManager = viewModel.memoManager
        self.settings = viewModel.settings
    }

    private var isOpen: Bool {
        viewModel.state == .open
    }

    private var isFloatingPill: Bool {
        !viewModel.geometry.hasHardwareNotch && settings.nonNotchStyle == .floatingPill && !isOpen
    }

    private var topCornerRadius: CGFloat {
        if isOpen { return NotchGeometry.openTopCornerRadius }
        if viewModel.state == .peeking && settings.openOnHover { return 8 }
        return NotchGeometry.closedTopCornerRadius
    }

    private var bottomCornerRadius: CGFloat {
        if isOpen { return NotchGeometry.openBottomCornerRadius }
        if viewModel.state == .peeking && settings.openOnHover { return 14 }
        return NotchGeometry.closedBottomCornerRadius
    }

    private var islandSize: CGSize {
        viewModel.currentIslandSize
    }

    private var showLiveMusicClosed: Bool {
        !isOpen &&
        (mediaEngine.snapshot.isPlaying || !mediaEngine.isPlayerIdle) &&
        mediaEngine.snapshot.hasMeaningfulTrack
    }

    public var body: some View {
        ZStack(alignment: .top) {
            Color.clear

            if !viewModel.isHiddenForFullscreen {
                ZStack(alignment: .top) {
                    // 收起态边缘舒适点击热区（兼容 macOS 物理刘海光标屏障，让鼠标停在刘海下边缘点击也能立即展开）
                    if !isOpen {
                        Color.white.opacity(0.001)
                            .frame(width: islandSize.width + 16, height: islandSize.height + 10)
                            .contentShape(Rectangle())
                            .onTapGesture {
                                viewModel.open()
                            }
                    }

                    islandContainer
                        .padding(.top, isFloatingPill ? 6 : 0)
                }
                .transition(.opacity.combined(with: .scale(scale: 0.92, anchor: .top)))
            }
        }
        .frame(
            width: viewModel.geometry.windowSize.width,
            height: viewModel.geometry.windowSize.height,
            alignment: .top
        )
        .preferredColorScheme(.dark)
    }

    private var morphAnimation: Animation {
        isOpen ? IslandMotion.shellOpen : IslandMotion.shellClose
    }

    private var islandContainer: some View {
        // 预留弹性过冲余量（处于 windowSize 的 shadowPadding 内），确保弹簧峰值舒展不被裁平
        let canvasWidth = max(viewModel.geometry.openSize.width, islandSize.width) + 20
        let canvasHeight = max(viewModel.geometry.openSize.height, islandSize.height) + 12

        let baseContent = ZStack(alignment: .top) {
            backgroundSurface

            VStack(spacing: 0) {
                if isOpen {
                    VStack(spacing: 0) {
                        notchSafeExpandedHeader
                            .frame(height: viewModel.geometry.topBarHeight)
                            .padding(.horizontal, NotchGeometry.openTopCornerRadius)

                        Spacer()
                            .frame(height: 10)

                        expandedTabContent
                            .padding(.horizontal, NotchGeometry.openTopCornerRadius + 18)
                            .frame(height: 128)
                            .padding(.bottom, viewModel.expandedBottomInset)
                            .id("\(viewModel.tabPresentationID)-\(settings.useEnglish)")
                            .transition(.asymmetric(insertion: .identity, removal: .opacity))
                    }
                    .frame(width: viewModel.geometry.openSize.width, alignment: .top)
                    .id(viewModel.expandedPresentationID)
                    .transition(
                        .asymmetric(
                            insertion: .opacity,
                            removal: .opacity.combined(with: .scale(scale: 0.92, anchor: .top))
                        )
                    )
                } else if showLiveMusicClosed {
                    MusicCompactView(
                        engine: mediaEngine,
                        settings: settings,
                        geometry: viewModel.geometry,
                        wingWidth: viewModel.currentCompactWingWidth,
                        topCornerRadius: topCornerRadius,
                        albumArtNamespace: albumArtNamespace
                    )
                    .id(viewModel.compactPresentationID)
                    .transition(.asymmetric(insertion: .identity, removal: .opacity))
                } else {
                    idleNotchFiller
                }
            }
        }
        .frame(width: canvasWidth, height: canvasHeight, alignment: .top)

        return Group {
            if isFloatingPill {
                baseContent
                    .clipShape(
                        CenteredRoundedRectShape(
                            islandWidth: islandSize.width,
                            islandHeight: islandSize.height,
                            cornerRadius: isOpen ? 24 : 16
                        )
                    )
                    .overlay(borderOverlay)
            } else {
                baseContent
                    .clipShape(
                        CenteredDynamicIslandShape(
                            islandWidth: islandSize.width,
                            islandHeight: islandSize.height,
                            topCornerRadius: topCornerRadius,
                            bottomCornerRadius: bottomCornerRadius
                        )
                    )
                    .overlay(borderOverlay)
            }
        }
        .shadow(
            color: ((isOpen && settings.expandedShadowEnabled) || viewModel.state == .peeking) ? .black.opacity(0.65) : .clear,
            radius: isOpen ? 16 : 6,
            y: isOpen ? 8 : 2
        )
        .animation(morphAnimation, value: islandSize)
        .animation(morphAnimation, value: mediaEngine.sneakPeekVisible)
        .overlay(alignment: .top) {
            if !isOpen {
                Color.clear
                    .frame(width: islandSize.width, height: islandSize.height)
                    .contentShape(Rectangle())
                    .onTapGesture {
                        viewModel.open()
                    }
            }
        }
        .onDrop(of: [.fileURL, .image, .url, .plainText], isTargeted: nil) { providers in
            if draggingTab != nil || viewModel.isReorderingTabs {
                draggingTab = nil
                viewModel.isReorderingTabs = false
                return false
            }
            guard settings.isTabEnabled(.shelf) else { return false }
            if !isOpen {
                viewModel.open(tab: .shelf)
            } else {
                viewModel.activeTab = .shelf
            }
            return shelfManager.acceptDrop(providers: providers)
        }
    }

    @ViewBuilder
    private var backgroundSurface: some View {
        ZStack {
            Color.black

            if settings.visualTheme == .ambientGlow && mediaEngine.snapshot.hasMeaningfulTrack && (isOpen || showLiveMusicClosed) {
                RadialGradient(
                    colors: [
                        mediaEngine.accentColor.opacity(isOpen ? 0.17 : 0.11),
                        .clear
                    ],
                    center: .bottomLeading,
                    startRadius: 12,
                    endRadius: isOpen ? 300 : 110
                )
                .mask(
                    // 顶部贴合屏幕边缘处渐隐为纯黑 #000000，防止任何亮色溢出产生顶边色差线
                    LinearGradient(
                        stops: [
                            .init(color: .clear, location: 0.0),
                            .init(color: .black, location: isOpen ? 0.22 : 0.15),
                            .init(color: .black, location: 1.0)
                        ],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                )
                .allowsHitTesting(false)
            } else if settings.visualTheme == .liquidGlass && isOpen {
                LinearGradient(
                    stops: [
                        .init(color: .clear, location: 0.0),
                        .init(color: .clear, location: 0.2),
                        .init(color: Color.white.opacity(0.05), location: 1.0)
                    ],
                    startPoint: .top,
                    endPoint: .bottom
                )
                .allowsHitTesting(false)
            }
        }
    }

    @ViewBuilder
    private var borderOverlay: some View {
        let baseStrokeColor: Color = {
            if settings.visualTheme == .liquidGlass {
                return isOpen ? Color.white.opacity(0.22) : Color.white.opacity(0.14)
            }
            if settings.visualTheme == .ambientGlow && isOpen && mediaEngine.snapshot.hasMeaningfulTrack {
                return mediaEngine.accentColor.opacity(0.26)
            }
            return isOpen ? Color.white.opacity(0.12) : Color.clear
        }()

        if isFloatingPill {
            CenteredRoundedRectShape(
                islandWidth: islandSize.width,
                islandHeight: islandSize.height,
                cornerRadius: isOpen ? 24 : 16
            )
            .stroke(baseStrokeColor, lineWidth: 0.85)
        } else {
            // 使用不闭合顶边的开口路径 + 顶部透明渐入，100% 消除屏幕顶边白线
            CenteredDynamicIslandOpenBorderShape(
                islandWidth: islandSize.width,
                islandHeight: islandSize.height,
                topCornerRadius: topCornerRadius,
                bottomCornerRadius: bottomCornerRadius
            )
            .stroke(
                LinearGradient(
                    stops: [
                        .init(color: .clear, location: 0.0),
                        .init(color: .clear, location: 0.06),
                        .init(color: baseStrokeColor, location: 0.22),
                        .init(color: baseStrokeColor, location: 1.0)
                    ],
                    startPoint: .top,
                    endPoint: .bottom
                ),
                lineWidth: 0.85
            )
        }
    }

    private var idleNotchFiller: some View {
        Color.clear
            .frame(width: islandSize.width, height: islandSize.height)
    }

    /// 严格三段对称展开态顶栏：[左翼 Tab 胶囊] — [中央物理摄像头硬件刘海禁区] — [右翼快捷工具]
    private var notchSafeExpandedHeader: some View {
        let wingWidth = viewModel.geometry.expandedWingWidth
        let cutoutWidth = viewModel.geometry.centerNotchCutoutWidth

        return HStack(spacing: 0) {
            HStack(spacing: 2) {
                let visible = settings.visibleTabs
                ForEach(Array(visible.enumerated()), id: \.element.id) { index, tab in
                    let isDragging = draggingTab == tab
                    // 从靠近中央物理刘海的一侧向左依次干脆滑出（零回弹）
                    let reverseOrder = max(0, visible.count - 1 - index)
                    tabPillButton(for: tab, revealDelay: 0.065 + Double(reverseOrder) * 0.032)
                        .background(
                            GeometryReader { geo in
                                Color.clear.preference(
                                    key: NotchTabFramePreferenceKey.self,
                                    value: [tab: geo.frame(in: .named("notchTabStrip"))]
                                )
                            }
                        )
                        .offset(x: tabOffsetX(for: tab, at: index))
                        .scaleEffect(isDragging ? 1.03 : 1.0)
                        .zIndex(isDragging ? 10 : 0)
                        .animation(.easeOut(duration: 0.14), value: isDragging)
                        .animation(isDragging ? nil : .spring(response: 0.28, dampingFraction: 0.90), value: dragTargetIndex)
                        .simultaneousGesture(
                            DragGesture(minimumDistance: 6, coordinateSpace: .named("notchTabStrip"))
                                .onChanged { value in
                                    handleTabDragChanged(tab: tab, value: value)
                                }
                                .onEnded { _ in
                                    endTabDrag()
                                }
                        )
                }
            }
            .coordinateSpace(name: "notchTabStrip")
            .onPreferenceChange(NotchTabFramePreferenceKey.self) { frames in
                guard draggingTab == nil else { return }
                if !framesNearlyEqual(tabFrames, frames) {
                    tabFrames = frames
                }
            }
            .padding(2.5)
            .background(Capsule().fill(Color.white.opacity(0.08)))
            .islandReveal(delay: 0.04, offsetX: 24, offsetY: -4, scale: 0.84, duration: 0.24)
            .padding(.leading, 12)
            .frame(width: wingWidth, alignment: .leading)
            .onDisappear {
                if draggingTab != nil {
                    draggingTab = nil
                    tabDragOffset = 0
                    dragTabFrames = []
                    viewModel.isReorderingTabs = false
                }
            }

            Color.clear
                .frame(width: cutoutWidth, height: viewModel.geometry.topBarHeight)

            HStack(spacing: 6) {
                Button {
                    withAnimation(.spring(duration: 0.20, bounce: 0)) {
                        viewModel.isPinnedOpen.toggle()
                    }
                } label: {
                    Image(systemName: viewModel.isPinnedOpen ? "pin.fill" : "pin")
                        .font(.system(size: 10.5, weight: .semibold))
                        .foregroundStyle(viewModel.isPinnedOpen ? Color.yellow : Color.white.opacity(isPinHovered ? 0.95 : 0.65))
                        .rotationEffect(.degrees(viewModel.isPinnedOpen ? -15 : (isPinHovered ? -8 : 0)))
                        .frame(width: 23, height: 23)
                        .background(Circle().fill(Color.white.opacity(viewModel.isPinnedOpen ? 0.18 : (isPinHovered ? 0.15 : 0.08))))
                }
                .buttonStyle(SpringPressButtonStyle())
                .scaleEffect(isPinHovered ? 1.07 : 1.0)
                .onHover { hovering in
                    withAnimation(.easeOut(duration: 0.16)) {
                        isPinHovered = hovering
                    }
                }
                .islandReveal(delay: 0.065, offsetX: -20, offsetY: -6, scale: 0.62, rotation: -20, duration: 0.24)
                .help(viewModel.isPinnedOpen ? localized("取消锁定展开", "Unpin") : localized("锁定展开不自动收起", "Keep open"))

                Button {
                    viewModel.onOpenSettings?()
                } label: {
                    Image(systemName: "gearshape.fill")
                        .font(.system(size: 10.5, weight: .semibold))
                        .foregroundStyle(.white.opacity(isSettingsHovered ? 0.96 : 0.68))
                        .rotationEffect(.degrees(isSettingsHovered ? 45 : 0))
                        .frame(width: 23, height: 23)
                        .background(Circle().fill(Color.white.opacity(isSettingsHovered ? 0.15 : 0.08)))
                }
                .buttonStyle(SpringPressButtonStyle())
                .scaleEffect(isSettingsHovered ? 1.07 : 1.0)
                .onHover { hovering in
                    withAnimation(.easeOut(duration: 0.18)) {
                        isSettingsHovered = hovering
                    }
                }
                .islandReveal(delay: 0.10, offsetX: -20, offsetY: -6, scale: 0.62, rotation: -90, duration: 0.26)
                .help(localized("打开偏好设置", "Open Settings"))

                Button {
                    viewModel.isPinnedOpen = false
                    viewModel.close(force: true)
                } label: {
                    Image(systemName: "chevron.up")
                        .font(.system(size: 10.5, weight: .bold))
                        .foregroundStyle(.white.opacity(isCollapseHovered ? 0.96 : 0.62))
                        .offset(y: isCollapseHovered ? -1.5 : 0)
                        .frame(width: 23, height: 23)
                        .background(Circle().fill(Color.white.opacity(isCollapseHovered ? 0.15 : 0.08)))
                }
                .buttonStyle(SpringPressButtonStyle())
                .scaleEffect(isCollapseHovered ? 1.07 : 1.0)
                .onHover { hovering in
                    withAnimation(.easeOut(duration: 0.16)) {
                        isCollapseHovered = hovering
                    }
                }
                .islandReveal(delay: 0.135, offsetX: -20, offsetY: 6, scale: 0.62, duration: 0.24)
                .help(localized("收起灵动岛", "Collapse"))
            }
            .padding(.trailing, 12)
            .frame(width: wingWidth, alignment: .trailing)
        }
    }

    private func tabPillButton(for tab: NotchTab, revealDelay: Double = 0.04) -> some View {
        let isSelected = viewModel.activeTab == tab

        return Button {
            withAnimation(.spring(duration: 0.22, bounce: 0)) {
                viewModel.activeTab = tab
            }
            if tab != .clipboard && tab != .memo {
                viewModel.onSearchFocusChanged?(false)
            }
        } label: {
            HStack(spacing: 4) {
                if !settings.useEnglish || isSelected {
                    Image(systemName: tab.systemImage)
                        .font(.system(size: 10, weight: .semibold))
                }
                Text(tab.compactTitle)
                    .font(.system(size: 11, weight: .semibold))
                    .lineLimit(1)
                    .fixedSize(horizontal: true, vertical: false)
            }
            .foregroundStyle(isSelected ? Color.black : Color.white.opacity(0.78))
            .padding(.horizontal, settings.useEnglish ? 6 : 9)
            .padding(.vertical, 5)
            .background {
                if isSelected {
                    Capsule()
                        .fill(Color.white)
                        .matchedGeometryEffect(id: "activeTabCapsule", in: tabNamespace)
                } else {
                    Capsule()
                        .fill(Color.white.opacity(0.001))
                }
            }
            .contentShape(Capsule())
            .islandReveal(delay: revealDelay, offsetX: 18, offsetY: -5, scale: 0.74, duration: 0.24)
        }
        .buttonStyle(.plain)
        .contentShape(Capsule())
        .help(localized("点击切换，拖动可调整顺序", "Click to switch, drag to reorder"))
    }

    @ViewBuilder
    private var expandedTabContent: some View {
        switch viewModel.activeTab {
        case .music:
            MusicExpandedView(
                engine: mediaEngine,
                settings: settings,
                albumArtNamespace: albumArtNamespace
            )
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        case .shelf:
            FileShelfView(shelfManager: shelfManager)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        case .clipboard:
            ClipboardHistoryView(
                clipboardManager: clipboardManager,
                onSearchFocusChanged: { focused in
                    viewModel.onSearchFocusChanged?(focused)
                }
            )
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        case .memo:
            MemoView(
                memoManager: memoManager,
                onFocusChanged: { focused in
                    viewModel.onSearchFocusChanged?(focused)
                },
                onDragReorderingChanged: { reordering in
                    viewModel.isReorderingTabs = reordering
                }
            )
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    private func tabOffsetX(for tab: NotchTab, at index: Int) -> CGFloat {
        guard let draggingTab else { return 0 }
        if tab == draggingTab {
            return tabDragOffset
        }
        guard dragStartIndex < dragTabFrames.count else { return 0 }
        let shift = dragTabFrames[dragStartIndex].width + 2
        if dragStartIndex < dragTargetIndex, index > dragStartIndex, index <= dragTargetIndex {
            return -shift
        }
        if dragStartIndex > dragTargetIndex, index >= dragTargetIndex, index < dragStartIndex {
            return shift
        }
        return 0
    }

    private func handleTabDragChanged(tab: NotchTab, value: DragGesture.Value) {
        let visible = settings.visibleTabs
        guard visible.count > 1, let startIdx = visible.firstIndex(of: tab) else { return }

        if draggingTab != tab {
            let frames = visible.compactMap { tabFrames[$0] }
            guard frames.count == visible.count else { return }
            dragTabFrames = frames
            dragStartIndex = startIdx
            dragTargetIndex = startIdx
            draggingTab = tab
            viewModel.isReorderingTabs = true
        }

        guard dragTabFrames.count == visible.count,
              dragStartIndex < dragTabFrames.count else { return }

        let startFrame = dragTabFrames[dragStartIndex]
        let stripMinX = dragTabFrames.first?.minX ?? startFrame.minX
        let stripMaxX = dragTabFrames.last?.maxX ?? startFrame.maxX
        let minOffset = stripMinX - startFrame.minX
        let maxOffset = stripMaxX - startFrame.maxX
        let clampedOffset = min(max(value.translation.width, minOffset), maxOffset)
        tabDragOffset = clampedOffset

        let draggedMidX = startFrame.midX + clampedOffset
        var newTarget = dragTargetIndex

        while newTarget + 1 < dragTabFrames.count {
            let threshold = (dragTabFrames[newTarget].midX + dragTabFrames[newTarget + 1].midX) / 2.0 + 4
            if draggedMidX > threshold {
                newTarget += 1
            } else {
                break
            }
        }
        while newTarget - 1 >= 0 {
            let threshold = (dragTabFrames[newTarget].midX + dragTabFrames[newTarget - 1].midX) / 2.0 - 4
            if draggedMidX < threshold {
                newTarget -= 1
            } else {
                break
            }
        }

        if newTarget != dragTargetIndex {
            dragTargetIndex = newTarget
        }
    }

    private func endTabDrag() {
        guard let tab = draggingTab else { return }
        let visible = settings.visibleTabs

        if dragTargetIndex != dragStartIndex,
           dragStartIndex < dragTabFrames.count,
           dragTargetIndex < visible.count {
            let startFrame = dragTabFrames[dragStartIndex]
            let releaseMinX = startFrame.minX + tabDragOffset
            let targetTab = visible[dragTargetIndex]

            var reorderedWidths = dragTabFrames.map(\.width)
            let movedWidth = reorderedWidths.remove(at: dragStartIndex)
            reorderedWidths.insert(movedWidth, at: dragTargetIndex)
            let stripMinX = dragTabFrames.first?.minX ?? 0
            let newMinX = stripMinX + reorderedWidths.prefix(dragTargetIndex).reduce(0) { $0 + $1 + 2 }
            let residualOffset = releaseMinX - newMinX

            var noAnim = Transaction()
            noAnim.disablesAnimations = true
            withTransaction(noAnim) {
                settings.moveTab(tab, to: targetTab)
                dragStartIndex = dragTargetIndex
                tabDragOffset = residualOffset
            }

            DispatchQueue.main.async {
                withAnimation(.spring(response: 0.24, dampingFraction: 0.90)) {
                    tabDragOffset = 0
                    draggingTab = nil
                }
                dragTabFrames = []
                viewModel.isReorderingTabs = false
            }
            return
        }

        withAnimation(.spring(response: 0.24, dampingFraction: 0.90)) {
            tabDragOffset = 0
            draggingTab = nil
        }
        dragTabFrames = []
        viewModel.isReorderingTabs = false
    }

    private func framesNearlyEqual(_ lhs: [NotchTab: CGRect], _ rhs: [NotchTab: CGRect]) -> Bool {
        guard lhs.count == rhs.count else { return false }
        for (key, lRect) in lhs {
            guard let rRect = rhs[key] else { return false }
            if abs(lRect.minX - rRect.minX) > 0.5 || abs(lRect.width - rRect.width) > 0.5 {
                return false
            }
        }
        return true
    }
}

private struct NotchTabFramePreferenceKey: PreferenceKey {
    static let defaultValue: [NotchTab: CGRect] = [:]
    static func reduce(value: inout [NotchTab: CGRect], nextValue: () -> [NotchTab: CGRect]) {
        value.merge(nextValue(), uniquingKeysWith: { _, new in new })
    }
}
