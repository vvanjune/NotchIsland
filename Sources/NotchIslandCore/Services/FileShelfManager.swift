import AppKit
import Foundation
import QuickLookThumbnailing
import UniformTypeIdentifiers

@MainActor
public final class FileShelfManager: ObservableObject {
    public static let shared = FileShelfManager()

    @Published public private(set) var items: [ShelfItem] = []
    @Published public var isInteractionLocked = false

    private let thumbnailCache: NSCache<NSUUID, NSImage> = {
        let cache = NSCache<NSUUID, NSImage>()
        cache.countLimit = 80
        return cache
    }()

    private let writer: SnapshotWriter<[ShelfItem]>
    private var generation = 0
    @Published public var failure: String?
    private let storageDirectory: URL
    private let metadataURL: URL
    private let managedFilesDirectory: URL
    private let fm = FileManager.default

    public init(storageDirectory: URL? = nil) {
        let baseDir = storageDirectory ?? fm.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
            .appendingPathComponent("NotchIsland", isDirectory: true)
            .appendingPathComponent("Shelf", isDirectory: true)
        self.storageDirectory = baseDir
        self.metadataURL = baseDir.appendingPathComponent("shelf_items.json")
        self.managedFilesDirectory = baseDir.appendingPathComponent("ManagedFiles", isDirectory: true)

        writer = SnapshotWriter(metadataURL)
        writer.onFailure = { [weak self] in self?.failure = localized("暂存架保存或清理失败，请检查磁盘空间", "Couldn’t update the shelf. Check free space.") }
        try? fm.createDirectory(at: managedFilesDirectory, withIntermediateDirectories: true)
        loadFromDisk()
    }

    public func addFiles(urls: [URL]) async {
        let epoch = generation
        for url in urls {
            let resolvedURL = url.standardizedFileURL
            let size = await Task.detached(priority: .utility) {
                FileManager.default.fileExists(atPath: resolvedURL.path) ? Self.fileSize(at: resolvedURL) : nil
            }.value
            guard generation == epoch else { return }
            guard let fileSize = size else { failure = localized("无法访问拖入的文件", "Can’t access this file"); continue }

            // 去重：如果已在暂存架则提到最前
            if let existingIndex = items.firstIndex(where: { $0.filePath == resolvedURL.path }) {
                let existing = items.remove(at: existingIndex)
                items.insert(existing, at: 0)
                continue
            }

            let kind: ShelfItemKind = Self.isImageFile(url: resolvedURL) ? .image : .file
            let item = ShelfItem(
                kind: kind,
                title: resolvedURL.lastPathComponent,
                filePath: resolvedURL.path,
                isManagedCopy: false,
                byteSize: fileSize
            )
            items.insert(item, at: 0)
        }
        saveToDisk()
    }

    private func store(_ data: Data, at url: URL) async throws -> Bool {
        let epoch = generation
        try await Task.detached(priority: .utility) {
            try data.write(to: url, options: .atomic)
        }.value
        guard epoch == generation else {
            try? fm.removeItem(at: url)
            return false
        }
        return true
    }

    public func addText(_ text: String) async {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }

        let filename = localized("文本片段", "Text") + "-\(Self.timestampFilename()).txt"
        let destURL = managedFilesDirectory.appendingPathComponent(filename)
        guard let data = text.data(using: .utf8) else { return }

        do {
            guard try await store(data, at: destURL) else { return }
            let itemKind: ShelfItemKind
            var linkStr: String?
            if let url = URL(string: trimmed),
               let scheme = url.scheme?.lowercased(),
               (scheme == "http" || scheme == "https"),
               url.host != nil {
                itemKind = .link
                linkStr = trimmed
            } else {
                itemKind = .text
            }
            let titlePreview = String(trimmed.prefix(36)).replacingOccurrences(of: "\n", with: " ")
            let item = ShelfItem(
                kind: itemKind,
                title: titlePreview,
                filePath: destURL.path,
                isManagedCopy: true,
                byteSize: Int64(data.count),
                linkURLString: linkStr
            )
            items.insert(item, at: 0)
            saveToDisk()
        } catch {
            failure = localized("暂存文本保存失败", "Couldn’t save text")
        }
    }

    public func addImageData(_ data: Data, fileExtension: String = "png") async {
        guard fileExtension.allSatisfy({ $0.isLetter || $0.isNumber }) else { return }
        guard !data.isEmpty else { return }
        let filename = localized("图片", "Image") + "-\(Self.timestampFilename()).\(fileExtension)"
        let destURL = managedFilesDirectory.appendingPathComponent(filename)
        do {
            guard try await store(data, at: destURL) else { return }
            let item = ShelfItem(
                kind: .image,
                title: filename,
                filePath: destURL.path,
                isManagedCopy: true,
                byteSize: Int64(data.count)
            )
            items.insert(item, at: 0)
            saveToDisk()
        } catch {
            failure = localized("暂存图片保存失败", "Couldn’t save image")
        }
    }

    public func acceptDrop(providers: [NSItemProvider], onComplete: (@MainActor () -> Void)? = nil) -> Bool {
        guard !providers.isEmpty else { return false }

        let epoch = generation
        let group = DispatchGroup()
        for provider in providers {
            if provider.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier) {
                group.enter()
                provider.loadItem(forTypeIdentifier: UTType.fileURL.identifier, options: nil) { [weak self] item, _ in
                    let url: URL?
                    if let data = item as? Data {
                        url = URL(dataRepresentation: data, relativeTo: nil)
                    } else if let directURL = item as? URL {
                        url = directURL
                    } else if let str = item as? String {
                        url = URL(string: str)
                    } else {
                        url = nil
                    }
                    Task { @MainActor in
                        defer { group.leave() }
                        guard let url, self?.generation == epoch else { return }
                        await self?.addFiles(urls: [url])
                    }
                }
            } else if provider.hasItemConformingToTypeIdentifier(UTType.image.identifier) {
                group.enter()
                provider.loadDataRepresentation(forTypeIdentifier: UTType.image.identifier) { [weak self] data, _ in
                    Task { @MainActor in
                        defer { group.leave() }
                        guard let data, self?.generation == epoch else { return }
                        await self?.addImageData(data)
                    }
                }
            } else if provider.hasItemConformingToTypeIdentifier(UTType.url.identifier) {
                group.enter()
                provider.loadItem(forTypeIdentifier: UTType.url.identifier, options: nil) { [weak self] item, _ in
                    let str: String?
                    if let url = item as? URL {
                        str = url.absoluteString
                    } else if let data = item as? Data {
                        str = String(data: data, encoding: .utf8)
                    } else {
                        str = item as? String
                    }
                    Task { @MainActor in
                        defer { group.leave() }
                        guard let str, self?.generation == epoch else { return }
                        await self?.addText(str)
                    }
                }
            } else if provider.hasItemConformingToTypeIdentifier(UTType.plainText.identifier) {
                group.enter()
                provider.loadObject(ofClass: NSString.self) { [weak self] object, _ in
                    let str = object as? String
                    Task { @MainActor in
                        defer { group.leave() }
                        guard let str, self?.generation == epoch else { return }
                        await self?.addText(str)
                    }
                }
            }
        }
        if let onComplete {
            group.notify(queue: .main) {
                Task { @MainActor in
                    guard self.generation == epoch else { return }
                    onComplete()
                }
            }
        }
        return true
    }

    public func remove(id: UUID) {
        guard let idx = items.firstIndex(where: { $0.id == id }) else { return }
        let removed = items.remove(at: idx)
        thumbnailCache.removeObject(forKey: id as NSUUID)
        if !items.contains(where: { $0.filePath == removed.filePath }) { retire(removed) }
        saveToDisk()
    }

    private func retire(_ item: ShelfItem) {
        guard item.isManagedCopy,
              item.fileURL.deletingLastPathComponent().standardizedFileURL.path == managedFilesDirectory.standardizedFileURL.path else { return }
        writer.retire(item.fileURL)
    }

    public func flush() { writer.flush() }

    public func clearAll() {
        generation &+= 1
        for item in items where item.isManagedCopy {
            retire(item)
        }
        items.removeAll()
        thumbnailCache.removeAllObjects()
        saveToDisk()
    }

    public func cleanupInvalidItems() async {
        let missing = await Task.detached(priority: .utility) { [items] in
            Set(items.filter { !FileManager.default.fileExists(atPath: $0.filePath) }.map(\.id))
        }.value
        let valid = items.filter { !missing.contains($0.id) }
        if valid.count != items.count {
            for id in missing {
                thumbnailCache.removeObject(forKey: id as NSUUID)
            }
            items = valid
            saveToDisk()
        }
    }

    public func revealInFinder(item: ShelfItem) {
        NSWorkspace.shared.activateFileViewerSelecting([item.fileURL])
    }

    public func copyToClipboard(item: ShelfItem) {
        guard fm.fileExists(atPath: item.filePath) else { failure = localized("原文件已失效", "Original file unavailable"); return }
        let pb = NSPasteboard.general
        pb.clearContents()
        if !pb.writeObjects([item.fileURL as NSURL]) { failure = localized("无法复制文件", "Couldn’t copy file") }
    }

    public func shareViaAirDrop(items targetItems: [ShelfItem]? = nil, anchorView: NSView? = nil) {
        let list = (targetItems ?? items).filter { fm.fileExists(atPath: $0.filePath) }
        guard !list.isEmpty else { return }
        let urls = list.map(\.fileURL)

        if let airDrop = NSSharingService(named: .sendViaAirDrop), airDrop.canPerform(withItems: urls) {
            isInteractionLocked = true
            airDrop.perform(withItems: urls)
            Task { @MainActor in
                try? await Task.sleep(for: .seconds(1.2))
                self.isInteractionLocked = false
            }
            return
        }

        if let anchorView {
            isInteractionLocked = true
            let picker = NSSharingServicePicker(items: urls)
            picker.show(relativeTo: anchorView.bounds, of: anchorView, preferredEdge: .minY)
            Task { @MainActor in
                try? await Task.sleep(for: .seconds(1.5))
                self.isInteractionLocked = false
            }
        }
    }

    // MARK: - 持久化与缩略图

    private func loadFromDisk() {
        guard let data = try? Data(contentsOf: metadataURL),
              let decoded = try? JSONDecoder().decode([ShelfItem].self, from: data) else {
            return
        }
        items = decoded
    }

    private func saveToDisk() { writer.save(items) }

    public func cachedThumbnail(for item: ShelfItem) -> NSImage? {
        thumbnailCache.object(forKey: item.id as NSUUID)
    }

    public func loadThumbnail(for item: ShelfItem) async -> NSImage? {
        if let cached = thumbnailCache.object(forKey: item.id as NSUUID) {
            return cached
        }
        let itemID = item.id
        let url = item.fileURL
        let fallback = NSWorkspace.shared.icon(for: UTType(filenameExtension: url.pathExtension) ?? .data)
        let request = QLThumbnailGenerator.Request(
            fileAt: url,
            size: CGSize(width: 96, height: 96),
            scale: 2.0,
            representationTypes: .thumbnail
        )
        let generated: NSImage? = await withCheckedContinuation { continuation in
            QLThumbnailGenerator.shared.generateBestRepresentation(for: request) { rep, _ in
                if let cgImage = rep?.cgImage {
                    continuation.resume(returning: NSImage(cgImage: cgImage, size: NSSize(width: cgImage.width, height: cgImage.height)))
                } else {
                    continuation.resume(returning: nil)
                }
            }
        }
        let finalImage = generated ?? fallback
        thumbnailCache.setObject(finalImage, forKey: itemID as NSUUID)
        return finalImage
    }

    nonisolated private static func fileSize(at url: URL) -> Int64 {
        let values = try? url.resourceValues(forKeys: [.fileSizeKey])
        return Int64(values?.fileSize ?? 0)
    }

    private static func isImageFile(url: URL) -> Bool {
        guard let type = UTType(filenameExtension: url.pathExtension) else { return false }
        return type.conforms(to: .image)
    }

    private static let filenameDateFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateFormat = "HHmmss-SSS"
        return formatter
    }()

    private static func timestampFilename() -> String {
        filenameDateFormatter.string(from: Date()) + "-" + UUID().uuidString
    }
}
