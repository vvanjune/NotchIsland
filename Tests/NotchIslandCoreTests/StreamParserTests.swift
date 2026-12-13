import XCTest
@testable import NotchIslandCore

final class StreamParserTests: XCTestCase {
    func testMultiByteUTF8SplitAcrossChunks() throws {
        var parser = JSONLinesStreamParser()
        let line1 = #"{"diff":false,"payload":{"title":"夜曲 🎵","artist":"周杰伦"}}"# + "\n"
        let line2 = #"{"diff":true,"payload":{"playing":true}}"# + "\r\n"

        let combined = Data((line1 + line2).utf8)
        // 在多字节 UTF-8 中文/Emoji 中间强行劈开
        let splitIndex = 28
        let chunk1 = combined.subdata(in: 0..<splitIndex)
        let chunk2 = combined.subdata(in: splitIndex..<combined.count)

        let out1 = parser.append(chunk1)
        XCTAssertTrue(out1.isEmpty)

        let out2 = parser.append(chunk2)
        XCTAssertEqual(out2.count, 2)

        let decoder = JSONDecoder()
        let msg1 = try decoder.decode(NowPlayingAdapterMessage.self, from: out2[0])
        XCTAssertEqual(msg1.payload?.title, "夜曲 🎵")
        XCTAssertEqual(msg1.payload?.artist, "周杰伦")

        let msg2 = try decoder.decode(NowPlayingAdapterMessage.self, from: out2[1])
        XCTAssertEqual(msg2.diff, true)
        XCTAssertEqual(msg2.payload?.playing, true)
    }

    func testEmptyLinesAreIgnoredAndOversizedBufferResetsSafely() {
        var parser = JSONLinesStreamParser(maxLineBytes: 1024)
        let lines = parser.append(Data("\n\r\n{\"diff\":false}\n".utf8))
        XCTAssertEqual(lines.count, 1)

        // 超过 maxLineBytes 的无换行垃圾块会自动清空保护内存
        let hugeGarbage = Data(repeating: 0x41, count: 2048)
        let outHuge = parser.append(hugeGarbage)
        XCTAssertTrue(outHuge.isEmpty)

        let validAfter = parser.append(Data("{\"diff\":true}\n".utf8))
        XCTAssertEqual(validAfter.count, 1)
    }
}
