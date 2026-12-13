import Foundation
import CryptoKit

public enum RepeatMode: Int, Codable, Sendable {
    case off = 1
    case one = 2
    case all = 3
}

public enum PlaybackSource: String, Codable, Sendable {
    case none
    case mediaRemote
    case appleMusic
    case spotify
}

public struct TrackSnapshot: Equatable, Sendable {
    public var bundleIdentifier: String
    public var source: PlaybackSource
    public var isPlaying: Bool
    public var title: String
    public var artist: String
    public var album: String
    public var elapsedTime: TimeInterval
    public var duration: TimeInterval
    public var playbackRate: Double
    public var isShuffled: Bool
    public var repeatMode: RepeatMode
    public var snapshotDate: Date
    public var artworkData: Data?
    public var artworkDigest: String?
    public var volume: Double
    public var isFavorite: Bool

    public init(
        bundleIdentifier: String = "",
        source: PlaybackSource = .none,
        isPlaying: Bool = false,
        title: String = "",
        artist: String = "",
        album: String = "",
        elapsedTime: TimeInterval = 0,
        duration: TimeInterval = 0,
        playbackRate: Double = 1.0,
        isShuffled: Bool = false,
        repeatMode: RepeatMode = .off,
        snapshotDate: Date = Date(),
        artworkData: Data? = nil,
        artworkDigest: String? = nil,
        volume: Double = 0.5,
        isFavorite: Bool = false
    ) {
        self.bundleIdentifier = bundleIdentifier
        self.source = source
        self.isPlaying = isPlaying
        self.title = title
        self.artist = artist
        self.album = album
        self.elapsedTime = elapsedTime
        self.duration = duration
        self.playbackRate = playbackRate
        self.isShuffled = isShuffled
        self.repeatMode = repeatMode
        self.snapshotDate = snapshotDate
        self.artworkData = artworkData
        self.artworkDigest = artworkDigest ?? artworkData.map { Self.computeDigest($0) }
        self.volume = volume
        self.isFavorite = isFavorite
    }

    public var hasMeaningfulTrack: Bool {
        !title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    public var trackKey: String {
        "\(bundleIdentifier)|\(title)|\(artist)|\(album)"
    }

    public static func computeDigest(_ data: Data) -> String {
        let digest = SHA256.hash(data: data)
        return digest.prefix(12).map { String(format: "%02x", $0) }.joined()
    }
}

public enum PlaybackTimelineCalculator {
    public static func safeDuration(_ duration: TimeInterval) -> TimeInterval {
        guard duration.isFinite, duration > 0 else { return 0 }
        return duration
    }

    public static func clampedTime(_ time: TimeInterval, duration: TimeInterval) -> TimeInterval {
        guard time.isFinite else { return 0 }
        let safeDur = safeDuration(duration)
        if safeDur <= 0 {
            return max(0, time)
        }
        return min(max(0, time), safeDur)
    }

    public static func estimatedPosition(
        snapshot: TrackSnapshot,
        at now: Date,
        optimisticTarget: (position: TimeInterval, setAt: Date, until: Date)? = nil
    ) -> TimeInterval {
        let safeDur = safeDuration(snapshot.duration)

        if let optimisticTarget, now <= optimisticTarget.until {
            if snapshot.isPlaying {
                let delta = max(0, now.timeIntervalSince(optimisticTarget.setAt))
                let rate = (snapshot.playbackRate.isFinite && snapshot.playbackRate > 0) ? snapshot.playbackRate : 1.0
                return clampedTime(optimisticTarget.position + delta * rate, duration: safeDur)
            } else {
                return clampedTime(optimisticTarget.position, duration: safeDur)
            }
        }

        guard snapshot.isPlaying else {
            return clampedTime(snapshot.elapsedTime, duration: safeDur)
        }

        // 防止异常 snapshotDate（如 distantPast 或来自微秒误差的未来时间）导致进度条跳变
        let rawDelta = now.timeIntervalSince(snapshot.snapshotDate)
        let delta: TimeInterval
        if !rawDelta.isFinite || rawDelta < 0 || rawDelta > 86_400 {
            delta = 0
        } else {
            delta = rawDelta
        }

        let rate = (snapshot.playbackRate.isFinite && snapshot.playbackRate > 0) ? snapshot.playbackRate : 1.0
        return clampedTime(snapshot.elapsedTime + delta * rate, duration: safeDur)
    }
}

public struct NowPlayingAdapterMessage: Decodable, Sendable {
    public let payload: NowPlayingAdapterPayload?
    public let diff: Bool?

    public init(payload: NowPlayingAdapterPayload?, diff: Bool?) {
        self.payload = payload
        self.diff = diff
    }
}

public struct NowPlayingAdapterPayload: Decodable, Sendable {
    public let title: String?
    public let artist: String?
    public let album: String?
    public let duration: Double?
    public let durationMicros: Double?
    public let elapsedTime: Double?
    public let elapsedTimeMicros: Double?
    public let shuffleMode: Int?
    public let repeatMode: Int?
    public let artworkData: String?
    public let timestamp: String?
    public let timestampEpochMicros: Double?
    public let playbackRate: Double?
    public let playing: Bool?
    public let parentApplicationBundleIdentifier: String?
    public let bundleIdentifier: String?
    public let volume: Double?

    public init(
        title: String? = nil,
        artist: String? = nil,
        album: String? = nil,
        duration: Double? = nil,
        durationMicros: Double? = nil,
        elapsedTime: Double? = nil,
        elapsedTimeMicros: Double? = nil,
        shuffleMode: Int? = nil,
        repeatMode: Int? = nil,
        artworkData: String? = nil,
        timestamp: String? = nil,
        timestampEpochMicros: Double? = nil,
        playbackRate: Double? = nil,
        playing: Bool? = nil,
        parentApplicationBundleIdentifier: String? = nil,
        bundleIdentifier: String? = nil,
        volume: Double? = nil
    ) {
        self.title = title
        self.artist = artist
        self.album = album
        self.duration = duration
        self.durationMicros = durationMicros
        self.elapsedTime = elapsedTime
        self.elapsedTimeMicros = elapsedTimeMicros
        self.shuffleMode = shuffleMode
        self.repeatMode = repeatMode
        self.artworkData = artworkData
        self.timestamp = timestamp
        self.timestampEpochMicros = timestampEpochMicros
        self.playbackRate = playbackRate
        self.playing = playing
        self.parentApplicationBundleIdentifier = parentApplicationBundleIdentifier
        self.bundleIdentifier = bundleIdentifier
        self.volume = volume
    }
}

public enum NowPlayingPayloadMerger {
    private static func parseISO8601(_ string: String) -> Date? {
        if let d = try? Date.ISO8601FormatStyle(includingFractionalSeconds: true).parse(string) {
            return d
        }
        return try? Date.ISO8601FormatStyle(includingFractionalSeconds: false).parse(string)
    }

    public static func merge(
        previous: TrackSnapshot,
        message: NowPlayingAdapterMessage,
        now: Date = Date()
    ) -> TrackSnapshot {
        guard let payload = message.payload else {
            return previous
        }

        let isDiff = message.diff ?? false

        let resolvedTitle = payload.title ?? (isDiff ? previous.title : "")
        let resolvedArtist = payload.artist ?? (isDiff ? previous.artist : "")
        let resolvedAlbum = payload.album ?? (isDiff ? previous.album : "")

        let resolvedBundleID: String = {
            if let parent = payload.parentApplicationBundleIdentifier, !parent.isEmpty {
                return parent
            }
            if let bid = payload.bundleIdentifier, !bid.isEmpty {
                return bid
            }
            if isDiff {
                return previous.bundleIdentifier
            }
            // 某些全量包会短暂省略 bundleIdentifier，若曲目相同则保留已识别的播放器 ID 防止角标消失
            if !previous.bundleIdentifier.isEmpty,
               resolvedTitle == previous.title,
               resolvedArtist == previous.artist {
                return previous.bundleIdentifier
            }
            return ""
        }()

        let isSameTrack =
            resolvedBundleID == previous.bundleIdentifier &&
            resolvedTitle == previous.title &&
            resolvedArtist == previous.artist &&
            resolvedAlbum == previous.album

        let resolvedDuration: TimeInterval = {
            if let micros = payload.durationMicros, micros.isFinite {
                return max(0, micros / 1_000_000.0)
            }
            if let sec = payload.duration, sec.isFinite {
                return max(0, sec)
            }
            return isDiff ? previous.duration : 0
        }()

        let resolvedTimestamp: Date = {
            if let epochMicros = payload.timestampEpochMicros, epochMicros.isFinite, epochMicros > 0 {
                return Date(timeIntervalSince1970: epochMicros / 1_000_000.0)
            }
            if let ts = payload.timestamp, let d = parseISO8601(ts) {
                return d
            }
            return isDiff ? now : now
        }()

        let resolvedIsPlaying = payload.playing ?? (isDiff ? previous.isPlaying : false)

        let resolvedRate: Double = {
            if let rate = payload.playbackRate, rate.isFinite, rate >= 0 {
                return rate
            }
            return isDiff ? previous.playbackRate : 1.0
        }()

        let resolvedElapsed: TimeInterval = {
            if let micros = payload.elapsedTimeMicros, micros.isFinite {
                return PlaybackTimelineCalculator.clampedTime(micros / 1_000_000.0, duration: resolvedDuration)
            }
            if let sec = payload.elapsedTime, sec.isFinite {
                return PlaybackTimelineCalculator.clampedTime(sec, duration: resolvedDuration)
            }
            if isDiff && isSameTrack {
                // 仅当由播放切到暂停且未携带新进度时，冻结到当前估算位置；已经在暂停中则不重复推进
                if previous.isPlaying && payload.playing == false {
                    return PlaybackTimelineCalculator.estimatedPosition(snapshot: previous, at: now)
                }
                return PlaybackTimelineCalculator.clampedTime(previous.elapsedTime, duration: resolvedDuration)
            }
            return 0
        }()

        let resolvedShuffled: Bool = {
            if let mode = payload.shuffleMode {
                return mode != 1
            }
            return isDiff ? previous.isShuffled : false
        }()

        let resolvedRepeat: RepeatMode = {
            if let mode = payload.repeatMode {
                return RepeatMode(rawValue: mode) ?? .off
            }
            return isDiff ? previous.repeatMode : .off
        }()

        // 核心修复：diff 更新且同曲目且 payload 未包含 artworkData 时，严格保留上一帧封面！
        // 若发生换歌但无新封面，清空旧封面以免错图滞留。
        let (resolvedArtworkData, resolvedArtworkDigest): (Data?, String?) = {
            if let base64 = payload.artworkData {
                let trimmed = base64.trimmingCharacters(in: .whitespacesAndNewlines)
                if trimmed.isEmpty {
                    return (nil, nil)
                }
                if let decoded = Data(base64Encoded: trimmed, options: .ignoreUnknownCharacters), !decoded.isEmpty {
                    return (decoded, TrackSnapshot.computeDigest(decoded))
                }
            }
            if isDiff && isSameTrack {
                return (previous.artworkData, previous.artworkDigest)
            }
            return (nil, nil)
        }()

        let resolvedVolume: Double = {
            if let vol = payload.volume, vol.isFinite {
                return min(max(0, vol), 1)
            }
            return isDiff ? previous.volume : 0.5
        }()

        return TrackSnapshot(
            bundleIdentifier: resolvedBundleID,
            source: .mediaRemote,
            isPlaying: resolvedIsPlaying,
            title: resolvedTitle,
            artist: resolvedArtist,
            album: resolvedAlbum,
            elapsedTime: resolvedElapsed,
            duration: resolvedDuration,
            playbackRate: resolvedRate,
            isShuffled: resolvedShuffled,
            repeatMode: resolvedRepeat,
            snapshotDate: resolvedTimestamp,
            artworkData: resolvedArtworkData,
            artworkDigest: resolvedArtworkDigest,
            volume: resolvedVolume,
            isFavorite: isSameTrack ? previous.isFavorite : false
        )
    }
}
