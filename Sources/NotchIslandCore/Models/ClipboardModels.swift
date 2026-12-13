import Foundation
import CryptoKit

public enum ClipboardItemKind: String, Codable, CaseIterable, Sendable {
    case text
    case link
    case image
    case file
}

public enum ClipboardFilter: String, CaseIterable, Identifiable, Sendable {
    case all
    case text
    case image
    case pinned

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .all: return localized("全部", "All")
        case .text: return localized("文本", "Text")
        case .image: return localized("图片", "Image")
        case .pinned: return localized("置顶", "Pinned")
        }
    }
}

public struct ClipboardItem: Identifiable, Codable, Equatable, Sendable {
    public static let maxSnippetCharacters = 160

    public let id: UUID
    public let kind: ClipboardItemKind
    public let contentHash: String
    public var textContent: String?
    /// 预先压缩截断的轻量展示摘要，严禁将几万字符原始大文本直接送进 SwiftUI Text 排版
    public let displaySnippet: String
    public let characterCount: Int
    public var imageFileName: String?
    public var imagePixelSize: CGSize?
    public var filePaths: [String]
    public var sourceAppBundleID: String?
    public var timestamp: Date
    public var isPinned: Bool

    private enum CodingKeys: String, CodingKey {
        case id
        case kind
        case contentHash
        case textContent
        case displaySnippet
        case characterCount
        case imageFileName
        case imagePixelSize
        case filePaths
        case sourceAppBundleID
        case timestamp
        case isPinned
    }

    public init(
        id: UUID = UUID(),
        kind: ClipboardItemKind,
        contentHash: String,
        textContent: String? = nil,
        displaySnippet: String? = nil,
        characterCount: Int? = nil,
        imageFileName: String? = nil,
        imagePixelSize: CGSize? = nil,
        filePaths: [String] = [],
        sourceAppBundleID: String? = nil,
        timestamp: Date = Date(),
        isPinned: Bool = false
    ) {
        self.id = id
        self.kind = kind
        self.contentHash = contentHash
        self.textContent = textContent
        self.imageFileName = imageFileName
        self.imagePixelSize = imagePixelSize
        self.filePaths = filePaths
        self.sourceAppBundleID = sourceAppBundleID
        self.timestamp = timestamp
        self.isPinned = isPinned
        self.characterCount = characterCount ?? (textContent?.count ?? 0)
        self.displaySnippet = displaySnippet ?? Self.makeSnippet(
            kind: kind,
            textContent: textContent,
            imagePixelSize: imagePixelSize,
            filePaths: filePaths
        )
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let id = try container.decode(UUID.self, forKey: .id)
        let kind = try container.decode(ClipboardItemKind.self, forKey: .kind)
        let contentHash = try container.decode(String.self, forKey: .contentHash)
        let textContent = try container.decodeIfPresent(String.self, forKey: .textContent)
        let imageFileName = try container.decodeIfPresent(String.self, forKey: .imageFileName)
        let imagePixelSize = try container.decodeIfPresent(CGSize.self, forKey: .imagePixelSize)
        let filePaths = try container.decodeIfPresent([String].self, forKey: .filePaths) ?? []
        let sourceAppBundleID = try container.decodeIfPresent(String.self, forKey: .sourceAppBundleID)
        let timestamp = try container.decode(Date.self, forKey: .timestamp)
        let isPinned = try container.decodeIfPresent(Bool.self, forKey: .isPinned) ?? false
        let decodedCharCount = try container.decodeIfPresent(Int.self, forKey: .characterCount)
        let decodedSnippet = try container.decodeIfPresent(String.self, forKey: .displaySnippet)

        self.init(
            id: id,
            kind: kind,
            contentHash: contentHash,
            textContent: textContent,
            displaySnippet: decodedSnippet,
            characterCount: decodedCharCount,
            imageFileName: imageFileName,
            imagePixelSize: imagePixelSize,
            filePaths: filePaths,
            sourceAppBundleID: sourceAppBundleID,
            timestamp: timestamp,
            isPinned: isPinned
        )
    }

    public var previewTitle: String {
        if kind == .file || kind == .image {
            return Self.makeSnippet(kind: kind, textContent: textContent, imagePixelSize: imagePixelSize, filePaths: filePaths)
        }
        return displaySnippet
    }

    public var secondaryMetaText: String? {
        switch kind {
        case .text:
            guard characterCount > 0 else { return nil }
            if characterCount >= 1000 {
                return String(format: localized("%.1fk 字", "%.1fk chars"), Double(characterCount) / 1000.0)
            }
            return localized("\(characterCount) 字", "\(characterCount) chars")
        case .link:
            if let text = textContent?.trimmingCharacters(in: .whitespacesAndNewlines),
               let host = URL(string: String(text.prefix(512)))?.host {
                return host
            }
            return nil
        case .image:
            if let size = imagePixelSize, size.width > 0, size.height > 0 {
                return "\(Int(size.width))×\(Int(size.height))"
            }
            return nil
        case .file:
            return filePaths.count > 1 ? localized("\(filePaths.count) 项", "\(filePaths.count) items") : nil
        }
    }

    public static func makeSnippet(
        kind: ClipboardItemKind,
        textContent: String?,
        imagePixelSize: CGSize?,
        filePaths: [String]
    ) -> String {
        switch kind {
        case .text, .link:
            guard let raw = textContent, !raw.isEmpty else { return "" }
            // 只取头部最多 480 个字符做空白折叠，避免巨型文本全量扫描
            let head = raw.prefix(480)
            var compact = ""
            compact.reserveCapacity(min(head.count, maxSnippetCharacters + 4))
            var lastWasSpace = true
            for ch in head {
                if ch.isWhitespace || ch.isNewline {
                    if !lastWasSpace {
                        compact.append(" ")
                        lastWasSpace = true
                    }
                } else {
                    compact.append(ch)
                    lastWasSpace = false
                }
                if compact.count >= maxSnippetCharacters {
                    break
                }
            }
            let trimmed = compact.trimmingCharacters(in: .whitespaces)
            if raw.count > maxSnippetCharacters && trimmed.count >= maxSnippetCharacters - 1 {
                return trimmed + "…"
            }
            return trimmed
        case .image:
            if let size = imagePixelSize, size.width > 0, size.height > 0 {
                return localized("图片 \(Int(size.width)) × \(Int(size.height))", "Image \(Int(size.width)) × \(Int(size.height))")
            }
            return localized("剪贴板图片", "Clipboard image")
        case .file:
            if filePaths.count == 1, let first = filePaths.first {
                return URL(fileURLWithPath: first).lastPathComponent
            }
            if let first = filePaths.first {
                return localized("\(URL(fileURLWithPath: first).lastPathComponent) 等 \(filePaths.count) 项", "\(URL(fileURLWithPath: first).lastPathComponent) · \(filePaths.count) items")
            }
            return localized("文件引用", "File reference")
        }
    }

    public static func hashString(_ text: String) -> String {
        hashData(Data(text.utf8))
    }

    public static func hashData(_ data: Data) -> String {
        let digest = SHA256.hash(data: data)
        return digest.map { String(format: "%02x", $0) }.joined()
    }
}
