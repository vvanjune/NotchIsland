import Foundation
import XCTest
@testable import NotchIslandCore

@MainActor
final class MemoAndTabsTests: XCTestCase {
    func testTabConfigDefaultsEnforcesMaxThreeAndPersistsOrder() throws {
        let suite = "TabConfig-\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }

        let settings = AppSettings(defaults: defaults)
        XCTAssertEqual(settings.tabOrder, [.music, .shelf, .clipboard, .memo])
        XCTAssertEqual(settings.visibleTabs, [.music, .shelf, .clipboard])

        // 最多勾选 3 个，未取消已有项前不能勾选第 4 个
        XCTAssertFalse(settings.canToggleTab(.memo, to: true))
        XCTAssertFalse(settings.setTab(.memo, enabled: true))
        XCTAssertEqual(settings.visibleTabs, [.music, .shelf, .clipboard])

        // 取消勾选暂存架后，可以勾选备忘录
        XCTAssertTrue(settings.setTab(.shelf, enabled: false))
        XCTAssertTrue(settings.canToggleTab(.memo, to: true))
        XCTAssertTrue(settings.setTab(.memo, enabled: true))
        XCTAssertEqual(settings.visibleTabs, [.music, .clipboard, .memo])

        // 拖动排序：将备忘录拖到最前
        settings.moveTab(.memo, to: .music)
        XCTAssertEqual(settings.visibleTabs, [.memo, .music, .clipboard])

        // 重新加载后顺序与启用状态保持持久化
        let reloaded = AppSettings(defaults: defaults)
        XCTAssertEqual(reloaded.tabOrder, settings.tabOrder)
        XCTAssertEqual(reloaded.visibleTabs, [.memo, .music, .clipboard])

        // 至少保留 1 个启用功能
        XCTAssertTrue(reloaded.setTab(.music, enabled: false))
        XCTAssertTrue(reloaded.setTab(.clipboard, enabled: false))
        XCTAssertEqual(reloaded.visibleTabs, [.memo])
        XCTAssertFalse(reloaded.canToggleTab(.memo, to: false))
        XCTAssertFalse(reloaded.setTab(.memo, enabled: false))
        XCTAssertEqual(reloaded.visibleTabs, [.memo])
    }

    func testActiveTabFallsBackWhenDisabled() throws {
        let suite = "ActiveFallback-\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }

        let settings = AppSettings(defaults: defaults)
        let model = IslandViewModel(settings: settings)
        model.activeTab = .clipboard

        XCTAssertTrue(settings.setTab(.clipboard, enabled: false))
        model.syncActiveTabWithEnabledTabs()
        XCTAssertEqual(model.activeTab, .music)
    }

    func testMemoManagerCRUDPinningAndPersistence() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("MemoTests-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: dir) }

        let manager = MemoManager(storageDirectory: dir)
        XCTAssertNil(manager.add("   \n  "))

        let first = try XCTUnwrap(manager.add("买牛奶\n顺路取快递", now: Date(timeIntervalSince1970: 100)))
        let second = try XCTUnwrap(manager.add("周会提纲", now: Date(timeIntervalSince1970: 200)))
        XCTAssertEqual(manager.items.map(\.id), [second.id, first.id])
        XCTAssertEqual(first.previewTitle, "买牛奶")
        XCTAssertEqual(first.previewBody, "顺路取快递")

        // 置顶后排到最前
        manager.togglePin(id: first.id)
        XCTAssertEqual(manager.items.map(\.id), [first.id, second.id])

        // 编辑内容并更新时间
        manager.update(id: second.id, content: "周会提纲（已更新）", now: Date(timeIntervalSince1970: 300))
        XCTAssertEqual(manager.items.first(where: { $0.id == second.id })?.content, "周会提纲（已更新）")

        // 拖动排序并验证持久化
        manager.move(id: second.id, to: first.id)
        XCTAssertEqual(manager.items.map(\.id), [second.id, first.id])

        // 刷盘后重新加载验证持久化（保持拖动后的自定义顺序）
        manager.flush()
        let restored = MemoManager(storageDirectory: dir)
        XCTAssertEqual(restored.items.map(\.id), [second.id, first.id])
        XCTAssertEqual(restored.items[0].content, "周会提纲（已更新）")
        XCTAssertTrue(restored.items[1].isPinned)

        // 清空未置顶只保留置顶项
        restored.clearUnpinned()
        XCTAssertEqual(restored.items.map(\.id), [first.id])
    }
}
