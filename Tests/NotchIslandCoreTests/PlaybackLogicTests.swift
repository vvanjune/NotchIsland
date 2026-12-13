import XCTest
@testable import NotchIslandCore

final class PlaybackLogicTests: XCTestCase {
    func testPausedTimelineDoesNotAdvance() {
        let now = Date()
        let snap = TrackSnapshot(
            bundleIdentifier: "com.apple.Music",
            source: .mediaRemote,
            isPlaying: false,
            title: "晴天",
            artist: "周杰伦",
            album: "叶惠美",
            elapsedTime: 42.5,
            duration: 269,
            playbackRate: 1.0,
            snapshotDate: now.addingTimeInterval(-30)
        )

        let pos = PlaybackTimelineCalculator.estimatedPosition(snapshot: snap, at: now)
        XCTAssertEqual(pos, 42.5, accuracy: 0.001)
    }

    func testPlayingTimelineAdvancesAndClampsToDuration() {
        let base = Date()
        let snap = TrackSnapshot(
            bundleIdentifier: "com.apple.Music",
            source: .mediaRemote,
            isPlaying: true,
            title: "稻香",
            artist: "周杰伦",
            album: "魔杰座",
            elapsedTime: 210,
            duration: 223,
            playbackRate: 1.0,
            snapshotDate: base
        )

        XCTAssertEqual(
            PlaybackTimelineCalculator.estimatedPosition(snapshot: snap, at: base.addingTimeInterval(5)),
            215,
            accuracy: 0.001
        )
        XCTAssertEqual(
            PlaybackTimelineCalculator.estimatedPosition(snapshot: snap, at: base.addingTimeInterval(50)),
            223,
            accuracy: 0.001
        )
    }

    func testInvalidDurationAndDistantPastSnapshotSafety() {
        let snap = TrackSnapshot(
            bundleIdentifier: "com.spotify.client",
            source: .spotify,
            isPlaying: true,
            title: "Test",
            artist: "Artist",
            elapsedTime: 10,
            duration: .nan,
            playbackRate: 1.0,
            snapshotDate: .distantPast
        )

        XCTAssertEqual(PlaybackTimelineCalculator.safeDuration(.nan), 0)
        XCTAssertEqual(PlaybackTimelineCalculator.safeDuration(-12), 0)
        // distantPast 异常时间差会被安全忽略为 0，而不是算出天文数字
        XCTAssertEqual(PlaybackTimelineCalculator.estimatedPosition(snapshot: snap, at: Date()), 10, accuracy: 0.001)
    }

    func testOptimisticSeekWindowPreventsSnapback() {
        let now = Date()
        let snap = TrackSnapshot(
            bundleIdentifier: "com.apple.Music",
            source: .mediaRemote,
            isPlaying: true,
            title: "Track",
            artist: "Artist",
            elapsedTime: 10,
            duration: 200,
            playbackRate: 1.0,
            snapshotDate: now
        )

        let target = (position: 120.0, setAt: now, until: now.addingTimeInterval(1.2))
        let posInsideWindow = PlaybackTimelineCalculator.estimatedPosition(
            snapshot: snap,
            at: now.addingTimeInterval(0.4),
            optimisticTarget: target
        )
        XCTAssertEqual(posInsideWindow, 120.4, accuracy: 0.01)

        let posAfterWindow = PlaybackTimelineCalculator.estimatedPosition(
            snapshot: snap,
            at: now.addingTimeInterval(2.0),
            optimisticTarget: target
        )
        XCTAssertEqual(posAfterWindow, 12.0, accuracy: 0.01)
    }

    func testPayloadMergerPreservesArtworkOnSameTrackDiffAndClearsOnTrackChange() {
        let artBytes = Data([0x89, 0x50, 0x4E, 0x47, 0x01, 0x02, 0x03])
        let base64Art = artBytes.base64EncodedString()
        let t0 = Date(timeIntervalSince1970: 1_700_000_000)

        let initialMsg = NowPlayingAdapterMessage(
            payload: NowPlayingAdapterPayload(
                title: "Song A",
                artist: "Artist A",
                album: "Album A",
                durationMicros: 180_000_000,
                elapsedTimeMicros: 20_000_000,
                artworkData: base64Art,
                timestampEpochMicros: 1_700_000_000_000_000,
                playing: true,
                bundleIdentifier: "com.apple.Music"
            ),
            diff: false
        )

        let snap1 = NowPlayingPayloadMerger.merge(previous: TrackSnapshot(), message: initialMsg, now: t0)
        XCTAssertEqual(snap1.title, "Song A")
        XCTAssertEqual(snap1.duration, 180, accuracy: 0.001)
        XCTAssertEqual(snap1.elapsedTime, 20, accuracy: 0.001)
        XCTAssertEqual(snap1.artworkData, artBytes)

        // 同曲目 diff 更新仅暂停，不携带 artworkData -> 必须保留封面并冻结时间
        let pauseDiffMsg = NowPlayingAdapterMessage(
            payload: NowPlayingAdapterPayload(playing: false),
            diff: true
        )
        let snap2 = NowPlayingPayloadMerger.merge(previous: snap1, message: pauseDiffMsg, now: t0.addingTimeInterval(5))
        XCTAssertFalse(snap2.isPlaying)
        XCTAssertEqual(snap2.artworkData, artBytes)
        XCTAssertEqual(snap2.elapsedTime, 25, accuracy: 0.01)

        // 切歌 diff 更新但暂未带新封面 -> 必须清空旧封面避免错图滞留
        let nextSongMsg = NowPlayingAdapterMessage(
            payload: NowPlayingAdapterPayload(title: "Song B", artist: "Artist B", playing: true),
            diff: true
        )
        let snap3 = NowPlayingPayloadMerger.merge(previous: snap2, message: nextSongMsg, now: t0.addingTimeInterval(6))
        XCTAssertEqual(snap3.title, "Song B")
        XCTAssertNil(snap3.artworkData)
    }

    func testTrackSnapshotEqualityIncludesElapsedAndSnapshotDate() {
        let d1 = Date(timeIntervalSince1970: 1000)
        let d2 = Date(timeIntervalSince1970: 1020)
        let a = TrackSnapshot(bundleIdentifier: "com.apple.Music", title: "X", elapsedTime: 30, snapshotDate: d1)
        let b = TrackSnapshot(bundleIdentifier: "com.apple.Music", title: "X", elapsedTime: 0, snapshotDate: d2)
        XCTAssertNotEqual(a, b)
    }

    @MainActor
    func testNonDiffPayloadWithoutBundleIDPreservesPlayerBadgeForSameTrack() {
        let prev = TrackSnapshot(
            bundleIdentifier: "com.apple.Music",
            source: .mediaRemote,
            isPlaying: true,
            title: "七里香",
            artist: "周杰伦",
            album: "七里香"
        )
        let nonDiffMissingBundle = NowPlayingAdapterMessage(
            payload: NowPlayingAdapterPayload(
                title: "七里香",
                artist: "周杰伦",
                album: "七里香",
                playing: true,
                bundleIdentifier: nil
            ),
            diff: false
        )
        let merged = NowPlayingPayloadMerger.merge(previous: prev, message: nonDiffMissingBundle)
        XCTAssertEqual(merged.bundleIdentifier, "com.apple.Music")
        XCTAssertEqual(UnifiedMediaEngine.normalizedPlayerBundleID(for: "com.apple.WebKit.GPU"), "com.apple.Safari")
        XCTAssertEqual(UnifiedMediaEngine.normalizedPlayerBundleID(for: "com.netease.163music.helper"), "com.netease.163music")
        XCTAssertNotNil(UnifiedMediaEngine.resolvePlayerAppIcon(for: "com.apple.Music"))
    }
}
