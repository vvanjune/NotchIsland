import AppKit
import Combine
import XCTest
@testable import NotchIslandCore

@MainActor
final class ClipboardManagerTests: XCTestCase {
    private var tempDir: URL!

    override func setUp() async throws {
        tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("NotchIslandClipboardTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
    }

    override func tearDown() async throws {
        if let tempDir {
            try? FileManager.default.removeItem(at: tempDir)
        }
    }

    func testDeduplicationLinkDetectionAndPinnedRetention() {
        let manager = ClipboardManager(
            storageDirectory: tempDir,
            maxItemsProvider: { 2 },
            privacyFilterProvider: { true }
        )

        let t0 = Date(timeIntervalSince1970: 100)
        manager.ingestText("https://apple.com", timestamp: t0)
        manager.ingestText("第一条普通文本", timestamp: t0.addingTimeInterval(1))

        XCTAssertEqual(manager.items.count, 2)
        XCTAssertEqual(manager.items.last?.kind, .link)

        let linkID = manager.items.last!.id
        manager.togglePin(id: linkID)

        manager.ingestText("第二条普通文本", timestamp: t0.addingTimeInterval(2))
        XCTAssertEqual(manager.items.count, 2)
        XCTAssertTrue(manager.items.contains(where: { $0.id == linkID && $0.isPinned }))
        XCTAssertFalse(manager.items.contains(where: { $0.textContent == "第一条普通文本" }))

        manager.ingestText("第二条普通文本", timestamp: t0.addingTimeInterval(10))
        XCTAssertEqual(manager.items.count, 2)
    }

    func testPrivacyFilteringBlocksConcealedPasteboardTypes() {
        let manager = ClipboardManager(
            storageDirectory: tempDir,
            maxItemsProvider: { 50 },
            privacyFilterProvider: { true }
        )

        XCTAssertTrue(manager.shouldSkipForPrivacy(pasteboardTypeIdentifiers: [
            "public.utf8-plain-text",
            "org.nspasteboard.ConcealedType"
        ]))
        XCTAssertTrue(manager.shouldSkipForPrivacy(pasteboardTypeIdentifiers: [
            "com.agilebits.onepassword"
        ]))
        XCTAssertFalse(manager.shouldSkipForPrivacy(pasteboardTypeIdentifiers: [
            "public.utf8-plain-text"
        ]))
    }

    func testPersistenceAndLegacyJSONBackwardCompatibility() throws {
        // 模拟旧版没有 displaySnippet 与 characterCount 字段的 JSON
        let legacyJSON = """
        [
          {
            "id": "\(UUID().uuidString)",
            "kind": "text",
            "contentHash": "legacyhash123",
            "textContent": "第一行\\n   第二行   \\n第三行",
            "filePaths": [],
            "timestamp": 1000,
            "isPinned": false
          }
        ]
        """
        let metaURL = tempDir.appendingPathComponent("clipboard_history.json")
        try Data(legacyJSON.utf8).write(to: metaURL)

        let reloaded = ClipboardManager(storageDirectory: tempDir, maxItemsProvider: { 50 }, privacyFilterProvider: { true })
        XCTAssertEqual(reloaded.items.count, 1)
        XCTAssertEqual(reloaded.items[0].displaySnippet, "第一行 第二行 第三行")
        XCTAssertGreaterThan(reloaded.items[0].characterCount, 0)
    }

    func testHugeTextTruncationAndAsyncThumbnailDoesNotEmitObjectWillChange() async throws {
        let manager = ClipboardManager(storageDirectory: tempDir, maxItemsProvider: { 60 }, privacyFilterProvider: { true })

        // 200,000 字符巨型文本：摘要必须被严格截断在 <= 165 字符内
        let hugeLog = String(repeating: "SwiftUI NotchIsland log line with unicode 中文 🚀\n", count: 4500)
        manager.ingestText(hugeLog)
        XCTAssertEqual(manager.items.count, 1)
        XCTAssertLessThanOrEqual(manager.items[0].displaySnippet.count, 165)

        // 插入一张真实图片并重新创建一个新 manager（清空内存缓存，模拟首次打开剪贴板从磁盘加载缩略图）
        let img = NSImage(size: NSSize(width: 64, height: 64))
        img.lockFocus()
        NSColor.systemBlue.setFill()
        NSBezierPath(rect: NSRect(x: 0, y: 0, width: 64, height: 64)).fill()
        img.unlockFocus()
        let tiff = try XCTUnwrap(img.tiffRepresentation)
        manager.ingestImageData(tiff)

        let freshManager = ClipboardManager(storageDirectory: tempDir, maxItemsProvider: { 60 }, privacyFilterProvider: { true })
        let imageItem = try XCTUnwrap(freshManager.items.first(where: { $0.kind == .image }))

        var changeEmissions = 0
        let cancellable = freshManager.objectWillChange.sink { _ in
            changeEmissions += 1
        }
        defer { cancellable.cancel() }

        let loadedThumb = await freshManager.loadThumbnail(for: imageItem)
        XCTAssertNotNil(loadedThumb)
        // 核心防死锁断言：加载缩略图绝不能触发 ObservableObject 变更广播！
        XCTAssertEqual(changeEmissions, 0)
    }
}

extension ClipboardManagerTests {
    func testMissingImagePreservesPasteboard() {
        let manager = ClipboardManager(storageDirectory: tempDir)
        let board = NSPasteboard.withUniqueName()
        defer { board.releaseGlobally() }
        board.clearContents()
        XCTAssertTrue(board.setString("original", forType: .string))
        XCTAssertEqual(board.string(forType: .string), "original")
        let missing = ClipboardItem(kind: .image, contentHash: "missing", imageFileName: "absent.png")
        XCTAssertFalse(manager.copyToPasteboard(item: missing, pasteboard: board))
        XCTAssertEqual(board.string(forType: .string), "original")
        XCTAssertNil(manager.copiedBannerItemID)
        XCTAssertNotNil(manager.failure)
    }

    func testLowerLimitWithoutNewCopy() throws {
        var limit = 40
        let manager = ClipboardManager(storageDirectory: tempDir, maxItemsProvider: { limit })
        for i in 0..<40 { manager.ingestText("item-\(i)") }
        let pinned = try XCTUnwrap(manager.items.last?.id)
        manager.togglePin(id: pinned)
        limit = 20
        manager.applyCapacityLimit()
        XCTAssertEqual(manager.items.count, 20)
        XCTAssertEqual(manager.items.first?.id, pinned)
        XCTAssertEqual(ClipboardManager(storageDirectory: tempDir).items.count, 20)
    }

    func testClearWhileImagePending() async throws {
        let manager = ClipboardManager(storageDirectory: tempDir)
        let data = try XCTUnwrap(NSImage(systemSymbolName: "star", accessibilityDescription: nil)?.tiffRepresentation)
        manager.ingestImageDataAsync(data, sourceAppBundleID: nil)
        manager.clearUnpinned()
        manager.ingestImageDataAsync(data, sourceAppBundleID: "new")
        for _ in 0..<100 where manager.items.isEmpty { try await Task.sleep(for: .milliseconds(20)) }
        XCTAssertEqual(manager.items.map(\.sourceAppBundleID), ["new"])
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: tempDir.appendingPathComponent("Images").path).count, 1)
    }
}
