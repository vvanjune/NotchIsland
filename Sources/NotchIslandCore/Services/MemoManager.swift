import AppKit
import Foundation

@MainActor
public final class MemoManager: ObservableObject {
    public static let shared = MemoManager()

    @Published public private(set) var items: [MemoItem] = []
    @Published public var copiedBannerItemID: UUID?
    @Published public var failure: String?

    private let storageDirectory: URL
    private let metadataURL: URL
    private let writer: SnapshotWriter<[MemoItem]>
    private let fm = FileManager.default
    private var bannerResetTask: Task<Void, Never>?

    public init(storageDirectory: URL? = nil) {
        let baseDir = storageDirectory ?? fm.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
            .appendingPathComponent("NotchIsland", isDirectory: true)
            .appendingPathComponent("Memo", isDirectory: true)
        self.storageDirectory = baseDir
        self.metadataURL = baseDir.appendingPathComponent("memo_items.json")
        self.writer = SnapshotWriter(metadataURL)
        self.writer.onFailure = { [weak self] in
            self?.failure = localized("备忘录保存失败，请检查磁盘空间", "Couldn’t save memos. Check free space.")
        }
        try? fm.createDirectory(at: baseDir, withIntermediateDirectories: true)
        loadFromDisk()
    }

    @discardableResult
    public func add(_ rawContent: String, now: Date = Date()) -> MemoItem? {
        let trimmed = rawContent.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }

        let item = MemoItem(content: trimmed, isPinned: false, createdAt: now, updatedAt: now)
        let insertIndex = items.prefix(while: \.isPinned).count
        items.insert(item, at: insertIndex)
        saveToDisk()
        return item
    }

    public func update(id: UUID, content rawContent: String, now: Date = Date()) {
        guard let idx = items.firstIndex(where: { $0.id == id }) else { return }
        let trimmed = rawContent.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            delete(id: id)
            return
        }
        guard items[idx].content != trimmed else { return }
        items[idx].content = trimmed
        items[idx].updatedAt = now
        saveToDisk()
    }

    public func togglePin(id: UUID) {
        guard let idx = items.firstIndex(where: { $0.id == id }) else { return }
        var item = items.remove(at: idx)
        item.isPinned.toggle()
        if item.isPinned {
            items.insert(item, at: 0)
        } else {
            let insertIndex = items.prefix(while: \.isPinned).count
            items.insert(item, at: insertIndex)
        }
        saveToDisk()
    }

    public func move(id draggedID: UUID, to targetID: UUID) {
        guard draggedID != targetID,
              let fromIndex = items.firstIndex(where: { $0.id == draggedID }),
              let toIndex = items.firstIndex(where: { $0.id == targetID }) else { return }
        let moved = items.remove(at: fromIndex)
        items.insert(moved, at: toIndex)
        saveToDisk()
    }

    public func delete(id: UUID) {
        items.removeAll { $0.id == id }
        saveToDisk()
    }

    public func clearUnpinned() {
        items.removeAll { !$0.isPinned }
        saveToDisk()
    }

    public func clearAll() {
        items.removeAll()
        saveToDisk()
    }

    public func copyToPasteboard(item: MemoItem) {
        let pb = NSPasteboard.general
        pb.clearContents()
        guard pb.setString(item.content, forType: .string) else {
            failure = localized("无法复制备忘录内容", "Couldn’t copy memo")
            return
        }
        copiedBannerItemID = item.id
        bannerResetTask?.cancel()
        bannerResetTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(1200))
            guard !Task.isCancelled else { return }
            if self?.copiedBannerItemID == item.id {
                self?.copiedBannerItemID = nil
            }
        }
    }

    public func flush() {
        writer.flush()
    }

    private func loadFromDisk() {
        guard let data = try? Data(contentsOf: metadataURL),
              let decoded = try? JSONDecoder().decode([MemoItem].self, from: data) else {
            return
        }
        items = decoded
    }

    private func saveToDisk() {
        writer.save(items)
    }
}
