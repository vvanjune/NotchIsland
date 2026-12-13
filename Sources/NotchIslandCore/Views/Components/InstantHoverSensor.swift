import AppKit
import SwiftUI

/// 专为非激活浮窗（`.nonactivatingPanel`）内 `ScrollView` 卡片设计的 120Hz 零延迟悬停分发器。
/// 彻底绕开 SwiftUI `.onHover` 在 `NSScrollView` 中跨卡片切换时的 `NSTrackingArea` 重建延迟。
@MainActor
final class InstantHoverHub {
    static let shared = InstantHoverHub()

    private var sensors: [WeakSensor] = []
    private var globalMonitor: Any?
    private var localMonitor: Any?
    private var pendingScrollReeval = false

    private struct WeakSensor {
        weak var value: InstantHoverSensorView?
    }

    private init() {}

    func register(_ sensor: InstantHoverSensorView) {
        prune()
        if !sensors.contains(where: { $0.value === sensor }) {
            sensors.append(WeakSensor(value: sensor))
        }
        ensureMonitorsRunning()
        // 避免在 SwiftUI view update / mount 同步事务中修改 @State
        DispatchQueue.main.async { [weak self] in
            self?.evaluate(at: NSEvent.mouseLocation)
        }
    }

    func unregister(_ sensor: InstantHoverSensorView) {
        sensors.removeAll { $0.value == nil || $0.value === sensor }
        if sensors.isEmpty {
            stopMonitors()
        }
    }

    func evaluateNow() {
        evaluate(at: NSEvent.mouseLocation)
    }

    private func prune() {
        sensors.removeAll { $0.value == nil }
    }

    private func ensureMonitorsRunning() {
        guard globalMonitor == nil && localMonitor == nil else { return }

        let mask: NSEvent.EventTypeMask = [.mouseMoved, .scrollWheel, .leftMouseUp]

        globalMonitor = NSEvent.addGlobalMonitorForEvents(matching: mask) { [weak self] event in
            let isScroll = event.type == .scrollWheel
            MainActor.assumeIsolated {
                self?.handlePointerEvent(isScroll: isScroll)
            }
        }

        localMonitor = NSEvent.addLocalMonitorForEvents(matching: mask) { [weak self] event in
            let isScroll = event.type == .scrollWheel
            MainActor.assumeIsolated {
                self?.handlePointerEvent(isScroll: isScroll)
            }
            return event
        }
    }

    private func stopMonitors() {
        if let globalMonitor {
            NSEvent.removeMonitor(globalMonitor)
            self.globalMonitor = nil
        }
        if let localMonitor {
            NSEvent.removeMonitor(localMonitor)
            self.localMonitor = nil
        }
        pendingScrollReeval = false
    }

    private func handlePointerEvent(isScroll: Bool) {
        evaluate(at: NSEvent.mouseLocation)
        if isScroll && !pendingScrollReeval {
            pendingScrollReeval = true
            DispatchQueue.main.async { [weak self] in
                guard let self else { return }
                self.pendingScrollReeval = false
                self.evaluate(at: NSEvent.mouseLocation)
            }
        }
    }

    func evaluate(at screenPoint: NSPoint, checkWindowOcclusion: Bool = true) {
        prune()
        guard !sensors.isEmpty else {
            stopMonitors()
            return
        }

        var candidateHits: [InstantHoverSensorView] = []
        for box in sensors {
            guard let sensor = box.value else { continue }
            if sensor.containsScreenPointLocally(screenPoint) {
                candidateHits.append(sensor)
            }
        }

        // 仅当光标实际命中了某张卡片时，才做一次顶层窗口遮挡校验（光标在卡片外时 0 次 WindowServer IPC）
        var activeSet = Set<ObjectIdentifier>()
        if !candidateHits.isEmpty {
            let topWindowNumber = checkWindowOcclusion
                ? NSWindow.windowNumber(at: screenPoint, belowWindowWithWindowNumber: 0)
                : 0
            for sensor in candidateHits {
                if topWindowNumber <= 0 || sensor.window?.windowNumber == topWindowNumber {
                    activeSet.insert(ObjectIdentifier(sensor))
                }
            }
        }

        var toDeactivate: [InstantHoverSensorView] = []
        var toActivate: [InstantHoverSensorView] = []

        for box in sensors {
            guard let sensor = box.value else { continue }
            let inside = activeSet.contains(ObjectIdentifier(sensor))
            if inside != sensor.isCurrentlyHovered {
                if inside {
                    toActivate.append(sensor)
                } else {
                    toDeactivate.append(sensor)
                }
            }
        }

        // 先熄灭离开的卡片，再点亮进入的卡片，全部在同一 RunLoop 帧内提交
        for sensor in toDeactivate {
            sensor.applyHoverState(false)
        }
        for sensor in toActivate {
            sensor.applyHoverState(true)
        }
    }
}

@MainActor
final class InstantHoverSensorView: NSView {
    var onHoverChanged: ((Bool) -> Void)?
    private(set) var isCurrentlyHovered = false

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = false
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    /// 完全透明穿透，绝不拦截点击、双击、拖拽或滚轮事件
    override func hitTest(_ point: NSPoint) -> NSView? {
        nil
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if window != nil {
            InstantHoverHub.shared.register(self)
        } else {
            isCurrentlyHovered = false
            InstantHoverHub.shared.unregister(self)
        }
    }

    override func viewDidMoveToSuperview() {
        super.viewDidMoveToSuperview()
        if superview == nil {
            isCurrentlyHovered = false
            InstantHoverHub.shared.unregister(self)
        }
    }

    func containsScreenPointLocally(_ screenPoint: NSPoint) -> Bool {
        guard let window,
              window.isVisible,
              window.frame.contains(screenPoint),
              !isHiddenOrHasHiddenAncestor else {
            return false
        }
        let windowPoint = window.convertPoint(fromScreen: screenPoint)
        let localPoint = convert(windowPoint, from: nil)
        // macOS 14+ NSView.clipsToBounds 默认为 false，visibleRect 可能大于自身 bounds，
        // 与 bounds 求交集后既精准锁定卡片自身，又自动裁掉 ScrollView 视口之外的区域。
        let hitRect = bounds.intersection(visibleRect)
        return !hitRect.isNull && !hitRect.isEmpty && hitRect.contains(localPoint)
    }

    func applyHoverState(_ hovering: Bool) {
        guard isCurrentlyHovered != hovering else { return }
        isCurrentlyHovered = hovering
        onHoverChanged?(hovering)
    }
}

private struct InstantHoverSensorRepresentable: NSViewRepresentable {
    let onHoverChanged: (Bool) -> Void

    func makeNSView(context: Context) -> InstantHoverSensorView {
        let view = InstantHoverSensorView()
        view.onHoverChanged = onHoverChanged
        return view
    }

    func updateNSView(_ nsView: InstantHoverSensorView, context: Context) {
        nsView.onHoverChanged = onHoverChanged
    }

    static func dismantleNSView(_ nsView: InstantHoverSensorView, coordinator: ()) {
        MainActor.assumeIsolated {
            nsView.onHoverChanged = nil
            InstantHoverHub.shared.unregister(nsView)
        }
    }
}

public extension View {
    /// 使用原生 AppKit 120Hz 实时坐标命中替代 SwiftUI `.onHover`，彻底消除跨卡片悬停延迟。
    func instantHover(_ onHoverChanged: @escaping (Bool) -> Void) -> some View {
        background(
            InstantHoverSensorRepresentable(onHoverChanged: onHoverChanged)
                .allowsHitTesting(false)
        )
    }
}
