import AppKit
import Combine
import SwiftUI

public final class NotchPanel: NSPanel {
    public var allowBecomingKey = false

    public override var canBecomeKey: Bool { allowBecomingKey }
    public override var canBecomeMain: Bool { false }

    public init(contentRect: NSRect) {
        super.init(
            contentRect: contentRect,
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        isFloatingPanel = true
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        isMovable = false
        titleVisibility = .hidden
        titlebarAppearsTransparent = true
        level = .mainMenu + 3
        collectionBehavior = [
            .canJoinAllSpaces,
            .fullScreenAuxiliary,
            .stationary,
            .ignoresCycle
        ]
        isReleasedWhenClosed = false
        acceptsMouseMovedEvents = true
    }
}

public final class NotchHostingView<Content: View>: NSHostingView<Content> {
    public var hitRectProvider: (() -> CGRect)?

    public override func hitTest(_ point: NSPoint) -> NSView? {
        if let hitRectProvider {
            let winPoint = superview?.convert(point, to: nil) ?? point
            let visibleRect = hitRectProvider().insetBy(dx: -8, dy: -8)
            if !visibleRect.contains(winPoint) {
                return nil
            }
        }
        return super.hitTest(point)
    }
}

@MainActor
public final class NotchPanelController: NSObject {
    public static let shared = NotchPanelController()

    public let viewModel: IslandViewModel
    private var notchPanel: NotchPanel?
    private var cornersWindow: NSWindow?
    private(set) var settingsWindow: NSWindow?
    private var presentingSettings = false
    private let interactionMonitor = GlobalInteractionMonitor()

    private var screenObserver: Any?
    private var wakeObserver: Any?
    private var probe: Task<Void, Never>?
    private var fullscreenTimerTask: Task<Void, Never>?
    private var cancellables = Set<AnyCancellable>()

    private override init() {
        self.viewModel = IslandViewModel()
        super.init()

        viewModel.onOpenSettings = { [weak self] in
            self?.showSettingsWindow()
        }
        viewModel.onSearchFocusChanged = { [weak self] focused in
            self?.updateKeyboardFocusAllowance(focused)
        }
    }

    public func start() {
        probe?.cancel()
        probe = MainThreadMonitor.start()
        viewModel.mediaEngine.start()
        viewModel.clipboardManager.startMonitoring()

        rebuildPanels()
        setupInteractionMonitor()
        setupSystemObservers()
        bindSettingsChanges()
    }

    public func stop() {
        probe?.cancel()
        probe = nil
        viewModel.shelfManager.flush()
        viewModel.memoManager.flush()
        presentingSettings = false
        settingsWindow?.close()
        settingsWindow = nil
        cancellables.removeAll()
        interactionMonitor.stop()
        fullscreenTimerTask?.cancel()
        fullscreenTimerTask = nil

        if let screenObserver {
            NotificationCenter.default.removeObserver(screenObserver)
            self.screenObserver = nil
        }
        if let wakeObserver {
            NSWorkspace.shared.notificationCenter.removeObserver(wakeObserver)
            self.wakeObserver = nil
        }

        viewModel.mediaEngine.stop()
        viewModel.clipboardManager.stopMonitoring()
        notchPanel?.close()
        cornersWindow?.close()
        notchPanel = nil
        cornersWindow = nil
    }

    public func showSettingsWindow() {
        // Leave menu tracking and the nonactivating panel's click handler first.
        guard !presentingSettings else { return }
        presentingSettings = true
        DispatchQueue.main.async { [weak self] in
            guard let self, self.presentingSettings else { return }
            defer { self.presentingSettings = false }
            let model = self.viewModel
            if model.state != .closed || model.isEditingText || model.isHoveringIsland {
                model.isPinnedOpen = false
                model.isHoveringIsland = false
                model.close(force: true)
                self.interactionMonitor.resetHoverAfterCollapse(at: NSEvent.mouseLocation)
            }
            let window = self.settingsWindow ?? self.makeSettingsWindow()
            self.settingsWindow = window
            if window.isMiniaturized { window.deminiaturize(nil) }
            window.makeKeyAndOrderFront(nil)
            if !NSApp.isActive { NSApp.activate() }
        }
    }

    private func makeSettingsWindow() -> NSWindow {
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 520, height: 466),
            styleMask: [.titled, .closable, .miniaturizable],
            backing: .buffered,
            defer: false
        )
        window.title = localized("NotchIsland 偏好设置", "NotchIsland Settings")
        window.center()
        window.isReleasedWhenClosed = false
        let hosting = NSHostingView(
            rootView: SettingsView(
                settings: viewModel.settings,
                clipboardManager: viewModel.clipboardManager,
                shelfManager: viewModel.shelfManager,
                memoManager: viewModel.memoManager
            )
        )
        // AppKit owns the fixed window size, independent of tab content.
        hosting.sizingOptions = []
        window.contentView = hosting
        return window
    }

    private func rebuildPanels() {
        let geometry = ScreenGeometryProvider.currentGeometry(preferredScreenUUID: viewModel.settings.preferredDisplayUUID)
        viewModel.geometry = geometry

        let winSize = geometry.windowSize
        let originX = (geometry.screenFrame.midX - winSize.width / 2.0).rounded()
        let originY = geometry.screenFrame.maxY - winSize.height
        let frame = NSRect(x: originX, y: originY, width: winSize.width, height: winSize.height)

        if let panel = notchPanel {
            panel.setFrame(frame, display: true)
        } else {
            let panel = NotchPanel(contentRect: frame)
            let hosting = NotchHostingView(rootView: NotchRootView(viewModel: viewModel))
            hosting.hitRectProvider = { [weak self] in
                guard let self else { return .zero }
                return self.viewModel.currentVisibleRectInWindow
            }
            panel.contentView = hosting
            panel.orderFrontRegardless()
            self.notchPanel = panel
        }

        updateCornersOverlay(geometry: geometry)
    }

    private func updateCornersOverlay(geometry: NotchGeometry) {
        let shouldShow = viewModel.settings.topScreenCornersEnabled && !viewModel.isHiddenForFullscreen
        if !shouldShow {
            cornersWindow?.orderOut(nil)
            return
        }

        let radius = CGFloat(viewModel.settings.topScreenCornerRadius)
        let cornerFrame = NSRect(
            x: geometry.screenFrame.minX,
            y: geometry.screenFrame.maxY - radius,
            width: geometry.screenFrame.width,
            height: radius
        )

        if let cw = cornersWindow {
            if cw.frame != cornerFrame {
                cw.setFrame(cornerFrame, display: true)
                (cw.contentView as? NSHostingView<TopScreenCornersOverlayView>)?.rootView =
                    TopScreenCornersOverlayView(radius: radius)
            }
            if !cw.isVisible { cw.orderFrontRegardless() }
        } else {
            let cw = NSWindow(
                contentRect: cornerFrame,
                styleMask: [.borderless],
                backing: .buffered,
                defer: false
            )
            cw.isReleasedWhenClosed = false
            cw.isOpaque = false
            cw.backgroundColor = .clear
            cw.hasShadow = false
            cw.ignoresMouseEvents = true
            cw.level = .mainMenu + 2
            cw.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
            cw.contentView = NSHostingView(rootView: TopScreenCornersOverlayView(radius: radius))
            cw.orderFrontRegardless()
            self.cornersWindow = cw
        }
    }

    private func setupInteractionMonitor() {
        interactionMonitor.hitRectProvider = { [weak self] in
            guard let self, let panel = self.notchPanel else { return .zero }
            let localRect = self.viewModel.currentVisibleRectInWindow.insetBy(dx: -6, dy: -6)
            return CGRect(
                x: panel.frame.minX + localRect.minX,
                y: panel.frame.minY + localRect.minY,
                width: localRect.width,
                height: localRect.height
            )
        }

        interactionMonitor.dragActivationRectProvider = { [weak self] in
            guard let self else { return .zero }
            let sf = self.viewModel.geometry.screenFrame
            let w: CGFloat = 280
            let h: CGFloat = 56
            return CGRect(x: sf.midX - w / 2.0, y: sf.maxY - h, width: w, height: h)
        }

        interactionMonitor.onMouseHoverChanged = { [weak self] hovering in
            self?.viewModel.handleGlobalHoverChanged(hovering)
        }

        interactionMonitor.onDragNearNotch = { [weak self] in
            guard let self, self.viewModel.settings.isTabEnabled(.shelf) else { return }
            self.viewModel.open(tab: .shelf)
        }

        interactionMonitor.onTopEdgeClick = { [weak self] point in
            guard let self, self.notchPanel?.isVisible == true,
                  self.viewModel.handleTopEdgeClick(at: point) else { return false }
            if self.viewModel.state == .closed {
                self.interactionMonitor.resetHoverAfterCollapse(at: point)
            }
            return true
        }

        interactionMonitor.onClickOutside = { [weak self] in
            guard let self, self.viewModel.state == .open else { return }
            self.viewModel.isEditingText = false
            self.viewModel.close()
        }

        interactionMonitor.start()
    }

    private func setupSystemObservers() {
        screenObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor in
                self?.rebuildPanels()
            }
        }

        wakeObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didWakeNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor in
                self?.rebuildPanels()
                self?.viewModel.mediaEngine.reconnectAfterWake()
                self?.viewModel.clipboardManager.startMonitoring()
            }
        }

        let workspace = NSWorkspace.shared.notificationCenter
        workspace.publisher(for: NSWorkspace.screensDidSleepNotification)
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in
                self?.fullscreenTimerTask?.cancel()
                self?.probe?.cancel()
                self?.viewModel.clipboardManager.stopMonitoring()
                self?.viewModel.mediaEngine.stop()
            }.store(in: &cancellables)
        workspace.publisher(for: NSWorkspace.screensDidWakeNotification)
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in
                self?.probe?.cancel()
                self?.probe = MainThreadMonitor.start()
                self?.viewModel.clipboardManager.startMonitoring()
                self?.viewModel.mediaEngine.start()
            }.store(in: &cancellables)
        workspace.publisher(for: NSWorkspace.activeSpaceDidChangeNotification)
            .merge(with: workspace.publisher(for: NSWorkspace.didActivateApplicationNotification),
                   workspace.publisher(for: NSWorkspace.screensDidWakeNotification))
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in self?.scheduleFullscreenCheck() }
            .store(in: &cancellables)
        scheduleFullscreenCheck()
    }

    private func scheduleFullscreenCheck() {
        fullscreenTimerTask?.cancel()
        fullscreenTimerTask = Task { [weak self] in
            var delay = 0.25
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(delay))
                delay = 15
                guard !Task.isCancelled, let self else { break }
                let shouldHide: Bool
                if self.viewModel.settings.hideInFullscreen && self.viewModel.state != .open {
                    let frame = self.viewModel.geometry.screenFrame
                    shouldHide = await Task.detached(priority: .utility) {
                        ScreenGeometryProvider.isFullscreenActive(on: frame)
                    }.value
                    guard !Task.isCancelled, self.viewModel.geometry.screenFrame == frame,
                          self.viewModel.settings.hideInFullscreen, self.viewModel.state != .open else { continue }
                } else {
                    shouldHide = false
                }
                if shouldHide != self.viewModel.isHiddenForFullscreen {
                    withAnimation(.easeInOut(duration: 0.2)) {
                        self.viewModel.isHiddenForFullscreen = shouldHide
                    }
                    self.updateCornersOverlay(geometry: self.viewModel.geometry)
                }
            }
        }
    }

    private func bindSettingsChanges() {
        viewModel.settings.$useEnglish.removeDuplicates().dropFirst()
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in
                self?.settingsWindow?.title = localized("NotchIsland 偏好设置", "NotchIsland Settings")
            }
            .store(in: &cancellables)

        viewModel.settings.$enabledTabs.removeDuplicates()
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in self?.viewModel.syncActiveTabWithEnabledTabs() }
            .store(in: &cancellables)

        viewModel.settings.$disabledMediaBundleIDs.removeDuplicates().dropFirst()
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in self?.viewModel.mediaEngine.recheckDisabledSources() }
            .store(in: &cancellables)

        viewModel.settings.$clipboardMaxItems.removeDuplicates()
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in self?.viewModel.clipboardManager.applyCapacityLimit() }
            .store(in: &cancellables)
        viewModel.settings.$hideInFullscreen.removeDuplicates().dropFirst()
            .map { _ in () }
            .merge(with: viewModel.$state.map { $0 == .open }.removeDuplicates().dropFirst().map { _ in () })
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in self?.scheduleFullscreenCheck() }
            .store(in: &cancellables)

        viewModel.settings.$topScreenCornersEnabled
            .combineLatest(viewModel.settings.$topScreenCornerRadius)
            .dropFirst()
            .receive(on: RunLoop.main)
            .sink { [weak self] _, _ in
                guard let self else { return }
                self.updateCornersOverlay(geometry: self.viewModel.geometry)
            }
            .store(in: &cancellables)
    }

    private func updateKeyboardFocusAllowance(_ allow: Bool) {
        if viewModel.isEditingText != allow { viewModel.isEditingText = allow }
        guard let panel = notchPanel, panel.allowBecomingKey != allow else { return }
        panel.allowBecomingKey = allow
        if allow {
            panel.makeKey()
        } else {
            panel.makeFirstResponder(nil)
            if panel.isKeyWindow { panel.resignKey() }
        }
    }
}
