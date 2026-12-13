import AppKit
import CoreGraphics
import Foundation

public enum ScreenGeometryProvider {
    @MainActor
    public static func currentGeometry(preferredScreenUUID: String = "") -> NotchGeometry {
        let screen = resolveTargetScreen(preferredUUID: preferredScreenUUID) ?? NSScreen.main ?? NSScreen.screens.first
        guard let screen else {
            return .fallback
        }
        return geometry(for: screen)
    }

    @MainActor
    public static func geometry(for screen: NSScreen) -> NotchGeometry {
        let frame = screen.frame
        let safeTop = screen.safeAreaInsets.top
        let menuBarHeight = max(24, frame.maxY - screen.visibleFrame.maxY)

        let metrics = computeNotchMetrics(
            screenWidth: frame.width,
            safeAreaTop: safeTop,
            menuBarHeight: menuBarHeight,
            leftAuxiliaryWidth: screen.auxiliaryTopLeftArea?.width,
            rightAuxiliaryWidth: screen.auxiliaryTopRightArea?.width
        )

        return NotchGeometry(
            screenFrame: frame,
            hasHardwareNotch: metrics.hasNotch,
            hardwareNotchSize: metrics.hardwareSize,
            closedSize: metrics.closedFrameSize,
            menuBarHeight: menuBarHeight
        )
    }

    public static func computeNotchMetrics(
        screenWidth: CGFloat,
        safeAreaTop: CGFloat,
        menuBarHeight: CGFloat,
        leftAuxiliaryWidth: CGFloat?,
        rightAuxiliaryWidth: CGFloat?
    ) -> (hasNotch: Bool, hardwareSize: CGSize, closedFrameSize: CGSize) {
        let hasNotch = safeAreaTop > 0
        let earAllowance = NotchGeometry.closedTopCornerRadius * 2

        if hasNotch {
            let rawHardwareWidth: CGFloat
            if let left = leftAuxiliaryWidth, let right = rightAuxiliaryWidth {
                rawHardwareWidth = max(150, screenWidth - left - right)
            } else {
                rawHardwareWidth = 180
            }
            let hardwareSize = CGSize(width: rawHardwareWidth, height: safeAreaTop)
            // 实心垂直腔体比物理刘海略宽 2pt 抗锯齿，外加左右外耳弧 2 * 6pt
            let closedFrameSize = CGSize(width: rawHardwareWidth + 2 + earAllowance, height: safeAreaTop)
            return (true, hardwareSize, closedFrameSize)
        } else {
            let closedHeight = max(24, min(32, menuBarHeight))
            return (false, .zero, CGSize(width: 184, height: closedHeight))
        }
    }

    public static func computeClosedSize(
        screenWidth: CGFloat,
        safeAreaTop: CGFloat,
        menuBarHeight: CGFloat,
        leftAuxiliaryWidth: CGFloat?,
        rightAuxiliaryWidth: CGFloat?
    ) -> (hasNotch: Bool, size: CGSize) {
        let m = computeNotchMetrics(
            screenWidth: screenWidth,
            safeAreaTop: safeAreaTop,
            menuBarHeight: menuBarHeight,
            leftAuxiliaryWidth: leftAuxiliaryWidth,
            rightAuxiliaryWidth: rightAuxiliaryWidth
        )
        return (m.hasNotch, m.closedFrameSize)
    }

    public static func screenUUID(for screen: NSScreen) -> String? {
        guard let number = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber else {
            return nil
        }
        let displayID = CGDirectDisplayID(number.uint32Value)
        guard let uuid = CGDisplayCreateUUIDFromDisplayID(displayID)?.takeRetainedValue() else {
            return nil
        }
        return CFUUIDCreateString(nil, uuid) as String
    }

    @MainActor
    public static func resolveTargetScreen(preferredUUID: String) -> NSScreen? {
        if !preferredUUID.isEmpty {
            if let matched = NSScreen.screens.first(where: { screenUUID(for: $0) == preferredUUID }) {
                return matched
            }
        }
        if let notched = NSScreen.screens.first(where: { $0.safeAreaInsets.top > 0 }) {
            return notched
        }
        return NSScreen.main ?? NSScreen.screens.first
    }

    /// 检查当前是否有普通应用的窗口覆盖了整个目标屏幕（全屏视频/游戏/展示）
    public static func isFullscreenActive(on screenFrame: CGRect) -> Bool {
        guard let windowList = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] else {
            return false
        }

        let ownPID = ProcessInfo.processInfo.processIdentifier
        for info in windowList {
            guard let pid = info[kCGWindowOwnerPID as String] as? pid_t, pid != ownPID else { continue }
            guard let layer = info[kCGWindowLayer as String] as? Int, layer == 0 else { continue }
            guard let ownerName = info[kCGWindowOwnerName as String] as? String,
                  ownerName != "Window Server",
                  ownerName != "Dock",
                  ownerName != "Control Center" else { continue }

            guard let boundsDict = info[kCGWindowBounds as String] as? [String: Any],
                  let x = boundsDict["X"] as? CGFloat,
                  let y = boundsDict["Y"] as? CGFloat,
                  let w = boundsDict["Width"] as? CGFloat,
                  let h = boundsDict["Height"] as? CGFloat else { continue }

            let coversWidth = abs(w - screenFrame.width) < 4
            let coversHeight = abs(h - screenFrame.height) < 4
            if coversWidth && coversHeight && abs(x - screenFrame.minX) < 10 && y <= 4 {
                return true
            }
        }
        return false
    }
}
