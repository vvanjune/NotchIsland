import Foundation

public struct JSONLinesStreamParser: Sendable {
    private var buffer = Data()
    private let maxLineBytes: Int

    public init(maxLineBytes: Int = 16 * 1024 * 1024) {
        self.maxLineBytes = max(1024, maxLineBytes)
    }

    public mutating func append(_ chunk: Data) -> [Data] {
        guard !chunk.isEmpty else { return [] }
        buffer.append(chunk)

        var lines: [Data] = []
        let newlineByte: UInt8 = 0x0A
        let carriageReturnByte: UInt8 = 0x0D

        while let newlineIndex = buffer.firstIndex(of: newlineByte) {
            var lineData = buffer[..<newlineIndex]
            if lineData.last == carriageReturnByte {
                lineData = lineData.dropLast()
            }
            if !lineData.isEmpty && lineData.count <= maxLineBytes {
                lines.append(Data(lineData))
            }
            let nextIndex = buffer.index(after: newlineIndex)
            buffer.removeSubrange(..<nextIndex)
        }

        if buffer.count > maxLineBytes {
            buffer.removeAll(keepingCapacity: false)
        }

        return lines
    }

    public mutating func reset() {
        buffer.removeAll(keepingCapacity: false)
    }
}
