import AppKit
import SwiftUI
import UniformTypeIdentifiers

@MainActor
public final class IslandViewModel: ObservableObject {
    public static let sneakPeekWingWidth: CGFloat = 132

    @Published public var state: NotchState = .closed
    @Published public var activeTab: NotchTab
    @Published public var isHoveringIsland = false
    @Published public var isPinnedOpen = false
    @Published public var isEditingText = false
    @Published public var isReorderingTabs = false
    @Published public var isHiddenForFullscreen = false
    @Published public var geometry: NotchGeometry = .fallback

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
        withAnimation(.spring(response: 0.38, dampingFraction: 0.78)) {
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
        withAnimation(.spring(response: 0.34, dampingFraction: 0.90)) {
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
                withAnimation(.spring(response: 0.26, dampingFraction: 0.80)) {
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
                withAnimation(.spring(response: 0.28, dampingFraction: 0.90)) {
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
    @ObservedObject public var shelfManager: FileShelfManager
    @ObservedObject public var clipboardManager: ClipboardManager
    @ObservedObject public var memoManager: MemoManager
    @ObservedObject public var settings: AppSettings

    @Namespace private var albumArtNamespace
    @Namespace private var tabNamespace
    @State private var draggingTab: NotchTab?
    @State private var tabDragOffset: CGFloat = 0
    @State private var tabDragStartMidX: CGFloat = 0
    @State private var tabFrames: [NotchTab: CGRect] = [:]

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
        isOpen
            ? .spring(response: 0.38, dampingFraction: 0.78, blendDuration: 0)
            : .spring(response: 0.34, dampingFraction: 0.90, blendDuration: 0)
    }

    private var islandContainer: some View {
        let baseContent = ZStack(alignment: .top) {
            backgroundSurface

            VStack(spacing: 0) {
                if isOpen {
                    notchSafeExpandedHeader
                        .frame(height: viewModel.geometry.topBarHeight)
                        .padding(.horizontal, topCornerRadius)

                    Spacer()
                        .frame(height: 10)

                    expandedTabContent
                        .padding(.horizontal, topCornerRadius + 18)
                        .frame(height: 128)
                        .padding(.bottom, viewModel.expandedBottomInset)
                        .id(viewModel.activeTab)
                        .id(settings.useEnglish)
                        .transition(.opacity)
                } else if showLiveMusicClosed {
                    MusicCompactView(
                        engine: mediaEngine,
                        settings: settings,
                        geometry: viewModel.geometry,
                        wingWidth: viewModel.currentCompactWingWidth,
                        topCornerRadius: topCornerRadius,
                        albumArtNamespace: albumArtNamespace
                    )
                } else {
                    idleNotchFiller
                }
            }
        }
        .frame(width: islandSize.width, height: islandSize.height, alignment: .top)

        return Group {
            if isFloatingPill {
                baseContent
                    .clipShape(RoundedRectangle(cornerRadius: isOpen ? 24 : 16, style: .continuous))
                    .overlay(borderOverlay)
            } else {
                baseContent
                    .clipShape(DynamicIslandShape(topCornerRadius: topCornerRadius, bottomCornerRadius: bottomCornerRadius))
                    .overlay(borderOverlay)
            }
        }
        .shadow(
            color: ((isOpen && settings.expandedShadowEnabled) || viewModel.state == .peeking) ? .black.opacity(0.65) : .clear,
            radius: isOpen ? 16 : 6,
            y: isOpen ? 8 : 2
        )
        .animation(morphAnimation, value: islandSize)
        .animation(morphAnimation, value: viewModel.state)
        .animation(morphAnimation, value: mediaEngine.sneakPeekVisible)
        .overlay {
            if !isOpen {
                Color.clear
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
            RoundedRectangle(cornerRadius: isOpen ? 24 : 16, style: .continuous)
                .strokeBorder(baseStrokeColor, lineWidth: 0.85)
        } else {
            // 使用不闭合顶边的开口路径 + 顶部透明渐入，100% 消除屏幕顶边白线
            DynamicIslandOpenBorderShape(topCornerRadius: topCornerRadius, bottomCornerRadius: bottomCornerRadius)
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
                ForEach(settings.visibleTabs) { tab in
                    let isDragging = draggingTab == tab
                    tabPillButton(for: tab)
                        .background(
                            GeometryReader { geo in
                                Color.clear.preference(
                                    key: NotchTabFramePreferenceKey.self,
                                    value: [tab: geo.frame(in: .named("notchTabStrip"))]
                                )
                            }
                        )
                        .offset(x: isDragging ? tabDragOffset : 0)
                        .scaleEffect(isDragging ? 1.04 : 1.0)
                        .zIndex(isDragging ? 10 : 0)
                        .animation(.spring(response: 0.2, dampingFraction: 0.85), value: isDragging)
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
                tabFrames = frames
            }
            .padding(2.5)
            .background(Capsule().fill(Color.white.opacity(0.08)))
            .padding(.leading, 12)
            .frame(width: wingWidth, alignment: .leading)

            Color.clear
                .frame(width: cutoutWidth, height: viewModel.geometry.topBarHeight)

            HStack(spacing: 6) {
                Button {
                    withAnimation(.spring(response: 0.25, dampingFraction: 0.8)) {
                        viewModel.isPinnedOpen.toggle()
                    }
                } label: {
                    Image(systemName: viewModel.isPinnedOpen ? "pin.fill" : "pin")
                        .font(.system(size: 10.5, weight: .semibold))
                        .foregroundStyle(viewModel.isPinnedOpen ? Color.yellow : Color.white.opacity(0.65))
                        .frame(width: 23, height: 23)
                        .background(Circle().fill(Color.white.opacity(viewModel.isPinnedOpen ? 0.16 : 0.08)))
                }
                .buttonStyle(SpringPressButtonStyle())
                .help(viewModel.isPinnedOpen ? localized("取消锁定展开", "Unpin") : localized("锁定展开不自动收起", "Keep open"))

                Button {
                    viewModel.onOpenSettings?()
                } label: {
                    Image(systemName: "gearshape.fill")
                        .font(.system(size: 10.5, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.68))
                        .frame(width: 23, height: 23)
                        .background(Circle().fill(Color.white.opacity(0.08)))
                }
                .buttonStyle(SpringPressButtonStyle())
                .help(localized("打开偏好设置", "Open Settings"))

                Button {
                    viewModel.isPinnedOpen = false
                    viewModel.close(force: true)
                } label: {
                    Image(systemName: "chevron.up")
                        .font(.system(size: 10.5, weight: .bold))
                        .foregroundStyle(.white.opacity(0.62))
                        .frame(width: 23, height: 23)
                        .background(Circle().fill(Color.white.opacity(0.08)))
                }
                .buttonStyle(SpringPressButtonStyle())
                .help(localized("收起灵动岛", "Collapse"))
            }
            .padding(.trailing, 12)
            .frame(width: wingWidth, alignment: .trailing)
        }
    }

    private func tabPillButton(for tab: NotchTab) -> some View {
        let isSelected = viewModel.activeTab == tab
        let badgeCount: Int = {
            switch tab {
            case .music: return 0
            case .shelf: return shelfManager.items.count
            case .clipboard: return clipboardManager.items.count
            case .memo: return memoManager.items.count
            }
        }()

        return Button {
            withAnimation(.easeOut(duration: 0.18)) {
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
                if badgeCount > 0 {
                    Text("\(min(badgeCount, 99))")
                        .font(.system(size: 9, weight: .bold).monospacedDigit())
                        .padding(.horizontal, 4)
                        .padding(.vertical, 0.5)
                        .background(Capsule().fill(isSelected ? Color.black.opacity(0.18) : Color.white.opacity(0.14)))
                }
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

    private func handleTabDragChanged(tab: NotchTab, value: DragGesture.Value) {
        guard settings.visibleTabs.count > 1, let currentFrame = tabFrames[tab] else { return }
        if draggingTab != tab {
            draggingTab = tab
            tabDragStartMidX = currentFrame.midX
            viewModel.isReorderingTabs = true
        }
        let currentVisualMidX = tabDragStartMidX + value.translation.width
        tabDragOffset = currentVisualMidX - currentFrame.midX

        let visible = settings.visibleTabs
        guard let currentIndex = visible.firstIndex(of: tab) else { return }
        if currentIndex + 1 < visible.count {
            let nextTab = visible[currentIndex + 1]
            if let nextFrame = tabFrames[nextTab], currentVisualMidX > nextFrame.midX {
                withAnimation(.spring(response: 0.24, dampingFraction: 0.85)) {
                    settings.moveTab(tab, to: nextTab)
                }
                return
            }
        }
        if currentIndex - 1 >= 0 {
            let prevTab = visible[currentIndex - 1]
            if let prevFrame = tabFrames[prevTab], currentVisualMidX < prevFrame.midX {
                withAnimation(.spring(response: 0.24, dampingFraction: 0.85)) {
                    settings.moveTab(tab, to: prevTab)
                }
            }
        }
    }

    private func endTabDrag() {
        withAnimation(.spring(response: 0.22, dampingFraction: 0.86)) {
            tabDragOffset = 0
            draggingTab = nil
        }
        viewModel.isReorderingTabs = false
    }
}

private struct NotchTabFramePreferenceKey: PreferenceKey {
    static let defaultValue: [NotchTab: CGRect] = [:]
    static func reduce(value: inout [NotchTab: CGRect], nextValue: () -> [NotchTab: CGRect]) {
        value.merge(nextValue(), uniquingKeysWith: { _, new in new })
    }
}
