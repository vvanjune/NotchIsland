import Foundation

public struct MemoItem: Identifiable, Codable, Equatable, Sendable {
    public let id: UUID
    public var content: String
    public var isPinned: Bool
    public let createdAt: Date
    public var updatedAt: Date

    public init(
        id: UUID = UUID(),
        content: String,
        isPinned: Bool = false,
        createdAt: Date = Date(),
        updatedAt: Date = Date()
    ) {
        self.id = id
        self.content = content
        self.isPinned = isPinned
        self.createdAt = createdAt
        self.updatedAt = updatedAt
    }

    public var previewTitle: String {
        let lines = content
            .components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
        return lines.first ?? content.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    public var previewBody: String? {
        let lines = content
            .components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
        guard lines.count > 1 else { return nil }
        return lines.dropFirst().joined(separator: " ")
    }

    public var characterCountText: String {
        localized("\(content.count) 字", "\(content.count) chars")
    }
}
