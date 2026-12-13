import AppKit
import Foundation

@MainActor
public final class GlobalInteractionMonitor {
    public var hitRectProvider: (() -> CGRect)?
    public var dragActivationRectProvider: (() -> CGRect)?

    public var onMouseHoverChanged: ((Bool) -> Void)?
    public var onDragNearNotch: (() -> Void)?
    var onTopEdgeClick: ((CGPoint) -> Bool)?
    public var onClickOutside: (() -> Void)?

    private var globalMoveMonitor: Any?
    private var globalDragMonitor: Any?
    private var globalMouseDownMonitor: Any?
    private var globalMouseUpMonitor: Any?

    private var localMouseDownMonitor: Any?
    private var localMoveMonitor: Any?
    private var localDragMonitor: Any?
    private var localMouseUpMonitor: Any?

    private var lastHoverState = false
    private var lastHoverEvalTime: TimeInterval = 0
    private var dragSessionCount: Int = -1
    private var hasNotifiedDragEntry = false
    private var dragCheckTask: Task<Void, Never>?
    private let dragPasteboard = NSPasteboard(name: .drag)

    public init() {}

    public func start() {
        stop()

        globalMoveMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.mouseMoved]) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.evaluateHoverThrottled(at: NSEvent.mouseLocation)
            }
        }

        localMoveMonitor = NSEvent.addLocalMonitorForEvents(matching: [.mouseMoved]) { [weak self] event in
            MainActor.assumeIsolated {
                self?.evaluateHoverThrottled(at: NSEvent.mouseLocation)
            }
            return event
        }

        globalMouseDownMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] event in
            let loc = NSEvent.mouseLocation
            let left = event.type == .leftMouseDown
            MainActor.assumeIsolated {
                guard let self else { return }
                self.dragSessionCount = self.dragPasteboard.changeCount
                self.hasNotifiedDragEntry = false
                if left, self.onTopEdgeClick?(loc) == true { return }
                if let rect = self.hitRectProvider?(), !rect.contains(loc) {
                    self.onClickOutside?()
                }
            }
        }

        // Global monitors exclude our own settings window.
        localMouseDownMonitor = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] event in
            // The top pixel can be outside SwiftUI's half-open hit region.
            if event.type == .leftMouseDown, let panel = event.window as? NotchPanel,
               self?.onTopEdgeClick?(panel.convertPoint(toScreen: event.locationInWindow)) == true {
                return nil
            }
            if let window = event.window, !(window is NotchPanel) {
                DispatchQueue.main.async { self?.onClickOutside?() }
            }
            return event
        }

        globalDragMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDragged]) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.evaluateDrag(at: NSEvent.mouseLocation)
            }
        }

        localDragMonitor = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDragged]) { [weak self] event in
            MainActor.assumeIsolated {
                self?.evaluateDrag(at: NSEvent.mouseLocation)
            }
            return event
        }

        globalMouseUpMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseUp]) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.handleMouseUp()
            }
        }

        localMouseUpMonitor = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseUp]) { [weak self] event in
            MainActor.assumeIsolated {
                self?.handleMouseUp()
            }
            return event
        }
    }

    public func stop() {
        dragCheckTask?.cancel()
        dragCheckTask = nil

        for monitor in [
            globalMoveMonitor,
            globalDragMonitor,
            globalMouseDownMonitor,
            globalMouseUpMonitor,
            localMouseDownMonitor,
            localMoveMonitor,
            localDragMonitor,
            localMouseUpMonitor
        ].compactMap({ $0 }) {
            NSEvent.removeMonitor(monitor)
        }
        globalMoveMonitor = nil
        globalDragMonitor = nil
        globalMouseDownMonitor = nil
        globalMouseUpMonitor = nil
        localMouseDownMonitor = nil
        localMoveMonitor = nil
        localDragMonitor = nil
        localMouseUpMonitor = nil
        lastHoverState = false
        hasNotifiedDragEntry = false
    }

    func resetHoverAfterCollapse(at point: CGPoint) {
        dragCheckTask?.cancel()
        // A stationary pointer must leave the compact island before re-entering.
        lastHoverState = hitRectProvider?().contains(point) ?? false
    }

    public func evaluateHover(at point: CGPoint) {
        guard let rect = hitRectProvider?() else { return }
        let inside = rect.contains(point)
        if inside != lastHoverState {
            lastHoverState = inside
            onMouseHoverChanged?(inside)
        }
    }

    private func evaluateHoverThrottled(at point: CGPoint) {
        let now = ProcessInfo.processInfo.systemUptime
        if !lastHoverState, now - lastHoverEvalTime < 0.03 {
            return
        }
        lastHoverEvalTime = now
        evaluateHover(at: point)
    }

    private func handleMouseUp() {
        hasNotifiedDragEntry = false
        dragSessionCount = -1
        dragCheckTask?.cancel()
        dragCheckTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(120))
            guard !Task.isCancelled, let self else { return }
            self.evaluateHover(at: NSEvent.mouseLocation)
        }
    }

    private func evaluateDrag(at point: CGPoint) {
        guard AppSettings.shared.autoOpenShelfOnDrag else { return }
        guard let targetRect = dragActivationRectProvider?() else { return }

        if targetRect.contains(point) {
            if !hasNotifiedDragEntry, dragSessionCount >= 0, dragPasteboard.changeCount != dragSessionCount {
                hasNotifiedDragEntry = true
                onDragNearNotch?()
            }
        } else {
            hasNotifiedDragEntry = false
        }
    }
}
