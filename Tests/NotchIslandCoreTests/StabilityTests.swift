import AppKit
import XCTest
@testable import NotchIslandCore

@MainActor
final class StabilityTests: XCTestCase {
    func testMenuBarVisibilityEchoDoesNotInvalidateSettings() async throws {
        let name = "MenuEcho-\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        let settings = AppSettings(defaults: defaults)
        var changes = 0
        let subscription = settings.objectWillChange.sink { changes += 1 }
        defer { subscription.cancel() }
        for _ in 0..<100 { settings.showMenuBarIcon = true }
        XCTAssertEqual(changes, 0)
        for _ in 0..<100 { settings.showMenuBarIcon = false }
        XCTAssertEqual(changes, 1)
        XCTAssertFalse(AppSettings(defaults: defaults).showMenuBarIcon)
        settings.showMenuBarIcon = true
        XCTAssertEqual(changes, 2)
    }

    func testGearCollapsesExpandedIslandAndAllowsReopening() async throws {
        _ = NSApplication.shared
        let controller = NotchPanelController.shared
        let model = controller.viewModel
        defer {
            controller.settingsWindow?.close()
            model.isPinnedOpen = false
            model.close(force: true)
        }
        for tab in NotchTab.allCases {
            model.open(tab: tab)
            model.isPinnedOpen = tab == .shelf
            model.isEditingText = tab == .clipboard
            model.onOpenSettings?()
            await withCheckedContinuation { continuation in
                DispatchQueue.main.async { continuation.resume() }
            }
            XCTAssertEqual(model.state, .closed)
            XCTAssertFalse(model.isPinnedOpen)
            XCTAssertFalse(model.isEditingText)
            XCTAssertFalse(model.isHoveringIsland)
            XCTAssertFalse(model.mediaEngine.isExpandedOpen)
            XCTAssertTrue(controller.settingsWindow?.isVisible == true)
            model.toggleOpen()
            XCTAssertEqual(model.state, .open)
            model.toggleOpen()
            XCTAssertEqual(model.state, .closed)
        }
    }

    func testHoverRequiresReentryAfterSettings() async {
        let monitor = GlobalInteractionMonitor()
        monitor.hitRectProvider = { CGRect(x: 0, y: 0, width: 100, height: 30) }
        var events: [Bool] = []
        monitor.onMouseHoverChanged = { events.append($0) }
        let inside = CGPoint(x: 10, y: 10)
        monitor.resetHoverAfterCollapse(at: inside)
        monitor.evaluateHover(at: inside)
        XCTAssertTrue(events.isEmpty)
        monitor.evaluateHover(at: CGPoint(x: 200, y: 40))
        monitor.evaluateHover(at: inside)
        XCTAssertEqual(events, [false, true])
    }

    func testRepeatedSettingsPresentation() async throws {
        _ = NSApplication.shared
        let controller = NotchPanelController.shared
        defer { controller.settingsWindow?.close() }
        var first: NSWindow?
        for _ in 0..<10 {
            for _ in 0..<10 { controller.showSettingsWindow() }
            await withCheckedContinuation { continuation in
                DispatchQueue.main.async { continuation.resume() }
            }
            let window = try XCTUnwrap(controller.settingsWindow)
            window.contentView?.layoutSubtreeIfNeeded()
            if let first { XCTAssertTrue(first === window) }
            first = window
            XCTAssertTrue(window.isVisible)
            window.close()
        }
    }

    func testMonitoringDrainsLatestHistoryOnStop() async throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: dir) }
        let manager = ClipboardManager(storageDirectory: dir, maxItemsProvider: { 10 })
        manager.startMonitoring()
        for i in 0..<40 {
            manager.ingestText("entry-\(i)", timestamp: Date(timeIntervalSince1970: Double(i)))
        }
        manager.stopMonitoring()
        let restored = ClipboardManager(storageDirectory: dir)
        XCTAssertEqual(restored.items.map(\.id), manager.items.map(\.id))
        XCTAssertEqual(restored.items.first?.textContent, "entry-39")
    }
}

extension StabilityTests {
    func testExpandedShadowPreference() async throws {
        let name = "Shadow-\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        let settings = AppSettings(defaults: defaults)
        XCTAssertTrue(settings.expandedShadowEnabled)
        settings.expandedShadowEnabled = false
        XCTAssertFalse(AppSettings(defaults: defaults).expandedShadowEnabled)
        settings.expandedShadowEnabled = true
        XCTAssertTrue(AppSettings(defaults: defaults).expandedShadowEnabled)
    }
}

extension StabilityTests {
    func testAllExpandedTabsShareUniformHeightWithoutMovingTop() async {
        let model = IslandViewModel()
        let full = model.geometry.openSize
        for tab in NotchTab.allCases {
            model.open(tab: tab)
            let size = model.currentIslandSize
            XCTAssertEqual(size.width, full.width)
            XCTAssertEqual(size.height, full.height)
            XCTAssertEqual(model.expandedBottomInset, 16)
            XCTAssertEqual(model.currentVisibleRectInWindow.maxY, model.geometry.windowSize.height)
        }
        model.close(force: true)
    }
}

extension StabilityTests {
    func testLanguageDefaultsToChineseAndPersists() async throws {
        let name = "Language-\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        let settings = AppSettings(defaults: defaults)
        XCTAssertFalse(settings.useEnglish)
        settings.useEnglish = true
        XCTAssertTrue(AppSettings(defaults: defaults).useEnglish)
        settings.useEnglish = false
        XCTAssertFalse(AppSettings(defaults: defaults).useEnglish)
    }
}

extension StabilityTests {
    func testScreenEdgeIncludesTopPixelAndExcludesControls() async {
        let model = IslandViewModel()
        let screen = model.geometry.screenFrame
        let top = CGPoint(x: screen.midX, y: screen.maxY)
        for depth in [CGFloat(0), 0.5, 1, 2] {
            let point = CGPoint(x: top.x, y: top.y - depth)
            model.handleGlobalHoverChanged(true)
            XCTAssertTrue(model.handleTopEdgeClick(at: point))
            XCTAssertEqual(model.state, .open)
            XCTAssertFalse(model.handleTopEdgeClick(at: CGPoint(x: top.x + 220, y: point.y)))
            XCTAssertTrue(model.handleTopEdgeClick(at: point))
            XCTAssertEqual(model.state, .closed)
        }
        XCTAssertFalse(model.handleTopEdgeClick(at: CGPoint(x: top.x, y: top.y + 1)))
        XCTAssertFalse(model.handleTopEdgeClick(at: CGPoint(x: top.x, y: top.y - 8)))
        XCTAssertFalse(model.handleTopEdgeClick(at: CGPoint(x: screen.minX, y: top.y)))
        model.isHiddenForFullscreen = true
        XCTAssertFalse(model.handleTopEdgeClick(at: top))
    }
}
