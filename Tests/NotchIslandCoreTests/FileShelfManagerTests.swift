import XCTest
@testable import NotchIslandCore

@MainActor
final class FileShelfManagerTests: XCTestCase {
    private var tempDir: URL!
    private var sampleFileURL: URL!

    override func setUp() async throws {
        tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("NotchIslandShelfTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)

        sampleFileURL = tempDir.appendingPathComponent("demo.txt")
        try Data("hello notch".utf8).write(to: sampleFileURL)
    }

    override func tearDown() async throws {
        if let tempDir {
            try? FileManager.default.removeItem(at: tempDir)
        }
    }

    func testAddFileDeduplicationAndCleanupMissingFiles() async throws {
        let shelf = FileShelfManager(storageDirectory: tempDir.appendingPathComponent("Shelf"))
        await shelf.addFiles(urls: [sampleFileURL])
        XCTAssertEqual(shelf.items.count, 1)
        XCTAssertEqual(shelf.items.first?.title, "demo.txt")

        // 重复拖入同一文件不重复增加
        await shelf.addFiles(urls: [sampleFileURL])
        XCTAssertEqual(shelf.items.count, 1)

        // 删除源文件后调用 cleanupInvalidItems 自动清理
        try FileManager.default.removeItem(at: sampleFileURL)
        await shelf.cleanupInvalidItems()
        shelf.flush()
        XCTAssertTrue(shelf.items.isEmpty)
    }

    func testManagedTextDropAndClearAllDeletesManagedFile() async {
        let shelfDir = tempDir.appendingPathComponent("Shelf")
        let shelf = FileShelfManager(storageDirectory: shelfDir)

        await shelf.addText("https://github.com/TheBoredTeam/boring.notch")
        XCTAssertEqual(shelf.items.count, 1)
        let storedItem = shelf.items[0]
        XCTAssertEqual(storedItem.kind, .link)
        XCTAssertTrue(FileManager.default.fileExists(atPath: storedItem.filePath))

        shelf.clearAll()
        shelf.flush()
        XCTAssertTrue(shelf.items.isEmpty)
        XCTAssertFalse(FileManager.default.fileExists(atPath: storedItem.filePath))
    }
}

extension FileShelfManagerTests {
    func testBurstKeepsIndependentCopiesAndRestoresIndex() async throws {
        let shelf = FileShelfManager(storageDirectory: tempDir)
        for i in 0..<100 { await shelf.addText("entry-\(i)") }
        XCTAssertEqual(Set(shelf.items.map(\.filePath)).count, 100)
        shelf.remove(id: try XCTUnwrap(shelf.items.first?.id))
        shelf.flush()
        let restored = FileShelfManager(storageDirectory: tempDir)
        XCTAssertEqual(restored.items.count, 99)
        for item in restored.items {
            XCTAssertEqual(try String(contentsOf: item.fileURL, encoding: .utf8), item.title)
        }
    }
}
