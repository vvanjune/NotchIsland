import Foundation

public enum ShelfItemKind: String, Codable, Sendable {
    case file
    case image
    case text
    case link
}

public struct ShelfItem: Identifiable, Codable, Equatable, Sendable {
    public let id: UUID
    public let kind: ShelfItemKind
    public let title: String
    public let filePath: String
    public let isManagedCopy: Bool
    public let byteSize: Int64
    public let createdAt: Date
    public let linkURLString: String?

    public init(
        id: UUID = UUID(),
        kind: ShelfItemKind,
        title: String,
        filePath: String,
        isManagedCopy: Bool,
        byteSize: Int64,
        createdAt: Date = Date(),
        linkURLString: String? = nil
    ) {
        self.id = id
        self.kind = kind
        self.title = title
        self.filePath = filePath
        self.isManagedCopy = isManagedCopy
        self.byteSize = byteSize
        self.createdAt = createdAt
        self.linkURLString = linkURLString
    }

    public var fileURL: URL {
        URL(fileURLWithPath: filePath)
    }

    public var formattedSize: String {
        if byteSize <= 0 {
            return "--"
        }
        return ByteCountFormatter.string(fromByteCount: byteSize, countStyle: .file)
    }
}
