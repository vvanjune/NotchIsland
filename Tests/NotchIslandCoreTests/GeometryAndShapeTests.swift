import AppKit
import SwiftUI
import XCTest
@testable import NotchIslandCore

final class GeometryAndShapeTests: XCTestCase {
    func testNotchedDisplayGeometryAndHardwareCutoutSafety() {
        let metrics = ScreenGeometryProvider.computeNotchMetrics(
            screenWidth: 1470,
            safeAreaTop: 32,
            menuBarHeight: 33,
            leftAuxiliaryWidth: 645.5,
            rightAuxiliaryWidth: 645.5
        )
        XCTAssertTrue(metrics.hasNotch)
        XCTAssertEqual(metrics.hardwareSize.width, 179.0, accuracy: 0.1)
        XCTAssertEqual(metrics.hardwareSize.height, 32.0, accuracy: 0.1)

        // 闭合态外框扣除左右 2*6pt 外耳弧后实心宽 181pt >= 硬件刘海 179pt
        let closedInnerWidth = metrics.closedFrameSize.width - NotchGeometry.closedTopCornerRadius * 2
        XCTAssertGreaterThanOrEqual(closedInnerWidth, metrics.hardwareSize.width)

        let geometry = NotchGeometry(
            screenFrame: CGRect(x: 0, y: 0, width: 1470, height: 956),
            hasHardwareNotch: true,
            hardwareNotchSize: metrics.hardwareSize,
            closedSize: metrics.closedFrameSize,
            menuBarHeight: 33
        )
        // 展开态正中央禁区必须大于物理硬件黑块宽度，左右两翼严格对称且 >= 190pt 以容纳 Tab 胶囊
        XCTAssertGreaterThan(geometry.centerNotchCutoutWidth, metrics.hardwareSize.width)
        XCTAssertGreaterThanOrEqual(geometry.expandedWingWidth, 190)
        XCTAssertEqual(
            geometry.expandedWingWidth * 2 + geometry.centerNotchCutoutWidth,
            geometry.expandedInnerBodyWidth,
            accuracy: 0.01
        )
    }

    func testNonNotchedDisplayFallbackCalculation() {
        let result = ScreenGeometryProvider.computeClosedSize(
            screenWidth: 2560,
            safeAreaTop: 0,
            menuBarHeight: 25,
            leftAuxiliaryWidth: nil,
            rightAuxiliaryWidth: nil
        )
        XCTAssertFalse(result.hasNotch)
        XCTAssertEqual(result.size.width, 184, accuracy: 0.1)
        XCTAssertEqual(result.size.height, 25, accuracy: 0.1)
    }

    func testDynamicIslandShapePathAndAnimatableData() {
        var shape = DynamicIslandShape(topCornerRadius: 6, bottomCornerRadius: 12)
        let rect = CGRect(x: 0, y: 0, width: 220, height: 32)
        let closedPath = shape.path(in: rect)
        XCTAssertFalse(closedPath.isEmpty)

        var openBorder = DynamicIslandOpenBorderShape(topCornerRadius: 18, bottomCornerRadius: 24)
        let borderPath = openBorder.path(in: CGRect(x: 0, y: 0, width: 640, height: 186))
        XCTAssertFalse(borderPath.isEmpty)
        XCTAssertEqual(borderPath.currentPoint?.x ?? -1, 640, accuracy: 0.01)
        XCTAssertEqual(borderPath.currentPoint?.y ?? -1, 0, accuracy: 0.01)

        shape.animatableData = AnimatablePair(18, 24)
        openBorder.animatableData = AnimatablePair(18, 24)
        XCTAssertEqual(shape.topCornerRadius, 18)
        XCTAssertEqual(openBorder.bottomCornerRadius, 24)
    }

    @MainActor
    func testCompactAlbumArtMarginMatchesBottomMarginAndDefaultClickToOpen() async throws {
        let geometry = NotchGeometry.fallback // 32pt 高度, 179pt 硬件刘海宽度
        XCTAssertEqual(geometry.compactCenterCutoutWidth, 179.0, accuracy: 0.01)

        let iconEdge = MusicCompactView.iconEdge(for: geometry.closedSize.height)
        let bottomMargin = (geometry.closedSize.height - iconEdge) / 2.0
        let rightMarginToNotch = MusicCompactView.verticalMargin(for: geometry.closedSize.height)
        XCTAssertEqual(bottomMargin, 5.0, accuracy: 0.01)
        XCTAssertEqual(rightMarginToNotch, bottomMargin, accuracy: 0.01)

        let wing = MusicCompactView.compactWingWidth(for: geometry.closedSize.height)
        // wing = 左边距(6) + 封面(22) + 右边距(5) = 33
        XCTAssertEqual(wing, 33.0, accuracy: 0.01)

        // 默认配置应为点击展开（openOnHover == false），鼠标悬停绝不自动展开
        let freshDefaults = UserDefaults(suiteName: "ClickToOpenTest-\(UUID().uuidString)")!
        let settings = AppSettings(defaults: freshDefaults)
        XCTAssertFalse(settings.openOnHover)

        let vm = IslandViewModel(
            mediaEngine: UnifiedMediaEngine(),
            shelfManager: FileShelfManager(storageDirectory: FileManager.default.temporaryDirectory.appendingPathComponent("HoverShelf-\(UUID().uuidString)")),
            clipboardManager: ClipboardManager(storageDirectory: FileManager.default.temporaryDirectory.appendingPathComponent("HoverClip-\(UUID().uuidString)")),
            settings: settings
        )
        vm.handleGlobalHoverChanged(true)
        try await Task.sleep(for: .milliseconds(220))
        XCTAssertNotEqual(vm.state, .open, "默认点击展开模式下鼠标悬停不应自动展开")

        vm.open()
        XCTAssertEqual(vm.state, .open, "点击后应立即展开")
    }

    @MainActor
    func testIslandViewModelEditingAndPinLocksPreventAutoClose() {
        let vm = IslandViewModel(
            mediaEngine: UnifiedMediaEngine(),
            shelfManager: FileShelfManager(storageDirectory: FileManager.default.temporaryDirectory.appendingPathComponent("TestShelf-\(UUID().uuidString)")),
            clipboardManager: ClipboardManager(storageDirectory: FileManager.default.temporaryDirectory.appendingPathComponent("TestClip-\(UUID().uuidString)")),
            settings: AppSettings(defaults: UserDefaults(suiteName: "NotchIslandTest-\(UUID().uuidString)")!)
        )
        vm.geometry = .fallback
        XCTAssertEqual(vm.closedDisplaySize, vm.geometry.closedSize)

        vm.open(tab: .clipboard)
        XCTAssertEqual(vm.state, .open)
        XCTAssertEqual(vm.activeTab, .clipboard)

        vm.isEditingText = true
        vm.close()
        XCTAssertEqual(vm.state, .open)

        vm.isEditingText = false
        vm.isPinnedOpen = true
        vm.close()
        XCTAssertEqual(vm.state, .open)

        vm.close(force: true)
        XCTAssertEqual(vm.state, .closed)
        XCTAssertFalse(vm.isEditingText)
    }

    @MainActor
    func testRealNotchPanelMountAndClipboardTabSwitchDoesNotFreeze() throws {
        let clipDir = FileManager.default.temporaryDirectory.appendingPathComponent("PanelMountClip-\(UUID().uuidString)")
        let shelfDir = FileManager.default.temporaryDirectory.appendingPathComponent("PanelMountShelf-\(UUID().uuidString)")
        defer {
            try? FileManager.default.removeItem(at: clipDir)
            try? FileManager.default.removeItem(at: shelfDir)
        }

        let clipManager = ClipboardManager(storageDirectory: clipDir, maxItemsProvider: { 100 }, privacyFilterProvider: { true })
        // 灌入 40 条文本（含一条 15 万字长日志）+ 图片 + 链接
        clipManager.ingestText(String(repeating: "Massive code block line 1234567890\n", count: 4500))
        for i in 0..<35 {
            clipManager.ingestText("剪贴板测试条目 #\(i) - NotchIsland 原生灵动岛")
        }
        clipManager.ingestText("https://github.com/TheBoredTeam/boring.notch")

        let img = NSImage(size: NSSize(width: 48, height: 48))
        img.lockFocus()
        NSColor.systemPurple.setFill()
        NSBezierPath(rect: NSRect(x: 0, y: 0, width: 48, height: 48)).fill()
        img.unlockFocus()
        if let tiff = img.tiffRepresentation {
            clipManager.ingestImageData(tiff)
        }

        let vm = IslandViewModel(
            mediaEngine: UnifiedMediaEngine(),
            shelfManager: FileShelfManager(storageDirectory: shelfDir),
            clipboardManager: clipManager,
            settings: AppSettings(defaults: UserDefaults(suiteName: "PanelMountSuite-\(UUID().uuidString)")!)
        )
        vm.geometry = .fallback

        let start = Date()
        let frame = NSRect(origin: .zero, size: vm.geometry.windowSize)
        let panel = NotchPanel(contentRect: frame)
        let hosting = NotchHostingView(rootView: NotchRootView(viewModel: vm))
        panel.contentView = hosting

        // 依次挂载并切换到音乐 -> 暂存架 -> 剪贴板，驱动主线程布局与 RunLoop
        vm.open(tab: .music)
        hosting.layoutSubtreeIfNeeded()
        RunLoop.main.run(until: Date().addingTimeInterval(0.03))

        vm.open(tab: .shelf)
        hosting.layoutSubtreeIfNeeded()
        RunLoop.main.run(until: Date().addingTimeInterval(0.03))

        vm.open(tab: .clipboard)
        hosting.layoutSubtreeIfNeeded()
        RunLoop.main.run(until: Date().addingTimeInterval(0.05))

        panel.close()
        let elapsed = Date().timeIntervalSince(start)
        XCTAssertLessThan(elapsed, 1.0, "切换到剪贴板并完成布局应在极短时间内无阻塞返回")
    }

    @MainActor
    func testInstantHoverSwitchesImmediatelyBetweenAdjacentCards() {
        let panel = NotchPanel(contentRect: NSRect(x: 100, y: 100, width: 400, height: 120))
        let container = NSView(frame: NSRect(x: 0, y: 0, width: 400, height: 120))
        panel.contentView = container

        let cardA = InstantHoverSensorView(frame: NSRect(x: 10, y: 16, width: 168, height: 88))
        let cardB = InstantHoverSensorView(frame: NSRect(x: 188, y: 16, width: 168, height: 88))

        var events: [String] = []
        cardA.onHoverChanged = { events.append($0 ? "A:on" : "A:off") }
        cardB.onHoverChanged = { events.append($0 ? "B:on" : "B:off") }

        container.addSubview(cardA)
        container.addSubview(cardB)
        panel.orderFrontRegardless()
        defer { panel.close() }

        // 命中卡片 A
        InstantHoverHub.shared.evaluate(at: NSPoint(x: 100 + 80, y: 100 + 50), checkWindowOcclusion: false)
        XCTAssertTrue(cardA.isCurrentlyHovered)
        XCTAssertFalse(cardB.isCurrentlyHovered)

        // 直接跨到卡片 B：必须在同一轮评估内先灭 A 再亮 B
        events.removeAll()
        InstantHoverHub.shared.evaluate(at: NSPoint(x: 100 + 240, y: 100 + 50), checkWindowOcclusion: false)
        XCTAssertFalse(cardA.isCurrentlyHovered)
        XCTAssertTrue(cardB.isCurrentlyHovered)
        XCTAssertEqual(events, ["A:off", "B:on"])

        // 移出窗口外：立即熄灭
        InstantHoverHub.shared.evaluate(at: NSPoint(x: 10, y: 10), checkWindowOcclusion: false)
        XCTAssertFalse(cardA.isCurrentlyHovered)
        XCTAssertFalse(cardB.isCurrentlyHovered)

        // 确认 hitTest 完全透明穿透
        XCTAssertNil(cardA.hitTest(NSPoint(x: 20, y: 20)))
    }
}
