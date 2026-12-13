import AppKit
import Combine
import SwiftUI

@MainActor
public final class UnifiedMediaEngine: ObservableObject {
    public static let shared = UnifiedMediaEngine()

    @Published public private(set) var snapshot = TrackSnapshot()
    @Published public private(set) var albumArt: NSImage?
    @Published public private(set) var isUsingAppIconFallback = false
    @Published public private(set) var accentColor: Color = .white
    @Published public private(set) var isPlayerIdle = true
    @Published public private(set) var sneakPeekVisible = false
    @Published public private(set) var sneakPeekText = ""
    @Published public var isExpandedOpen = false

    private let mediaRemoteClient = MediaRemoteAdapterClient()
    private let nativeControllers = NativePlayerControllers()

    private var streamTask: Task<Void, Never>?
    private var artworkTask: Task<Void, Never>?
    private var artworkGraceTask: Task<Void, Never>?
    private var idleDebounceTask: Task<Void, Never>?
    private var sneakPeekTask: Task<Void, Never>?

    private var artworkGeneration: UInt64 = 0
    private var lastProcessedArtworkDigest: String?
    private var lastMediaRemoteSnapshot = TrackSnapshot()
    private var lastMediaRemoteEventAt: Date = .distantPast
    private var optimisticSeek: (position: TimeInterval, setAt: Date, until: Date)?

    public init() {
        nativeControllers.onSnapshotUpdate = { [weak self] nativeSnapshot in
            self?.handleNativeSnapshot(nativeSnapshot)
        }
    }

    public func start() {
        stop()
        startMediaRemoteStream()
        nativeControllers.start()
    }

    public func stop() {
        streamTask?.cancel()
        streamTask = nil
        nativeControllers.stop()
        artworkTask?.cancel()
        artworkGraceTask?.cancel()
        idleDebounceTask?.cancel()
        sneakPeekTask?.cancel()
        mediaRemoteClient.stop()
    }

    public func reconnectAfterWake() {
        startMediaRemoteStream()
        Task {
            await nativeControllers.pollAnyRunningPlayer()
        }
    }

    public func estimatedPosition(at date: Date = Date()) -> TimeInterval {
        PlaybackTimelineCalculator.estimatedPosition(
            snapshot: snapshot,
            at: date,
            optimisticTarget: optimisticSeek
        )
    }

    // MARK: - 播放控制

    public func togglePlayPause() {
        let bid = snapshot.bundleIdentifier
        if bid == "com.apple.Music" || bid == "com.spotify.client" {
            Task {
                let ok = await nativeControllers.sendNativeCommand(bundleID: bid, appleScriptCommand: "playpause")
                if ok {
                    try? await Task.sleep(for: .milliseconds(80))
                    await nativeControllers.pollAnyRunningPlayer()
                } else {
                    mediaRemoteClient.sendCommand(.togglePlayPause)
                }
            }
            return
        }
        mediaRemoteClient.sendCommand(.togglePlayPause)
    }

    public func nextTrack() {
        let bid = snapshot.bundleIdentifier
        if bid == "com.apple.Music" || bid == "com.spotify.client" {
            Task {
                let ok = await nativeControllers.sendNativeCommand(bundleID: bid, appleScriptCommand: "next track")
                if ok {
                    try? await Task.sleep(for: .milliseconds(120))
                    await nativeControllers.pollAnyRunningPlayer()
                } else {
                    mediaRemoteClient.sendCommand(.nextTrack)
                }
            }
            return
        }
        mediaRemoteClient.sendCommand(.nextTrack)
    }

    public func previousTrack() {
        let bid = snapshot.bundleIdentifier
        if bid == "com.apple.Music" || bid == "com.spotify.client" {
            Task {
                let ok = await nativeControllers.sendNativeCommand(bundleID: bid, appleScriptCommand: "previous track")
                if ok {
                    try? await Task.sleep(for: .milliseconds(120))
                    await nativeControllers.pollAnyRunningPlayer()
                } else {
                    mediaRemoteClient.sendCommand(.previousTrack)
                }
            }
            return
        }
        mediaRemoteClient.sendCommand(.previousTrack)
    }

    public func seek(to seconds: TimeInterval) {
        let clamped = PlaybackTimelineCalculator.clampedTime(seconds, duration: snapshot.duration)
        let now = Date()
        optimisticSeek = (position: clamped, setAt: now, until: now.addingTimeInterval(1.2))
        snapshot.elapsedTime = clamped
        snapshot.snapshotDate = now

        let bid = snapshot.bundleIdentifier
        if bid == "com.apple.Music" || bid == "com.spotify.client" {
            Task {
                _ = await nativeControllers.sendNativeCommand(
                    bundleID: bid,
                    appleScriptCommand: "set player position to \(clamped)"
                )
            }
        }
        mediaRemoteClient.seek(to: clamped)
    }

    public func toggleShuffle() {
        let next = !snapshot.isShuffled
        snapshot.isShuffled = next
        let bid = snapshot.bundleIdentifier
        if bid == "com.apple.Music" {
            Task {
                _ = await nativeControllers.sendNativeCommand(bundleID: bid, appleScriptCommand: "set shuffle enabled to \(next ? "true" : "false")")
            }
            return
        }
        if bid == "com.spotify.client" {
            Task {
                _ = await nativeControllers.sendNativeCommand(bundleID: bid, appleScriptCommand: "set shuffling to \(next ? "true" : "false")")
            }
            return
        }
        mediaRemoteClient.setShuffle(enabled: next)
    }

    public func toggleRepeat() {
        let nextMode: RepeatMode
        switch snapshot.repeatMode {
        case .off: nextMode = .all
        case .all: nextMode = .one
        case .one: nextMode = .off
        }
        snapshot.repeatMode = nextMode

        let bid = snapshot.bundleIdentifier
        if bid == "com.apple.Music" {
            let modeWord = nextMode == .off ? "off" : (nextMode == .one ? "one" : "all")
            Task {
                _ = await nativeControllers.sendNativeCommand(bundleID: bid, appleScriptCommand: "set song repeat to \(modeWord)")
            }
            return
        }
        if bid == "com.spotify.client" {
            let repBool = nextMode != .off
            Task {
                _ = await nativeControllers.sendNativeCommand(bundleID: bid, appleScriptCommand: "set repeating to \(repBool ? "true" : "false")")
            }
            return
        }
        mediaRemoteClient.setRepeat(nextMode)
    }

    public var supportsVolumeControl: Bool {
        snapshot.bundleIdentifier == "com.apple.Music" || snapshot.bundleIdentifier == "com.spotify.client"
    }

    public var supportsFavorite: Bool {
        snapshot.bundleIdentifier == "com.apple.Music"
    }

    public func setVolume(_ level: Double) {
        let clamped = min(max(0, level), 1)
        snapshot.volume = clamped
        let pct = Int(clamped * 100)
        let bid = snapshot.bundleIdentifier
        guard supportsVolumeControl else { return }
        Task {
            _ = await nativeControllers.sendNativeCommand(bundleID: bid, appleScriptCommand: "set sound volume to \(pct)")
        }
    }

    public func toggleFavorite() {
        guard supportsFavorite else { return }
        let target = !snapshot.isFavorite
        snapshot.isFavorite = target
        Task {
            await nativeControllers.toggleFavoriteAppleMusic(newValue: target)
        }
    }

    public func openCurrentPlayerApp() {
        let bid = snapshot.bundleIdentifier
        guard !bid.isEmpty,
              let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bid) else { return }
        NSWorkspace.shared.openApplication(at: url, configuration: NSWorkspace.OpenConfiguration())
    }

    public func dismissSneakPeek() {
        sneakPeekTask?.cancel()
        sneakPeekTask = nil
        if sneakPeekVisible {
            withAnimation(.spring(response: 0.3, dampingFraction: 0.88)) {
                sneakPeekVisible = false
            }
        }
    }

    // MARK: - 内部状态融合

    private func startMediaRemoteStream() {
        streamTask?.cancel()
        let stream = mediaRemoteClient.startStream()
        streamTask = Task { [weak self] in
            for await message in stream {
                guard !Task.isCancelled else { break }
                self?.handleMediaRemoteMessage(message)
            }
        }
    }

    private func handleMediaRemoteMessage(_ message: NowPlayingAdapterMessage) {
        let merged = NowPlayingPayloadMerger.merge(previous: lastMediaRemoteSnapshot, message: message, now: Date())
        lastMediaRemoteSnapshot = merged
        lastMediaRemoteEventAt = Date()

        // 忽略无标题且未播放的空包
        if !merged.hasMeaningfulTrack && !merged.isPlaying {
            if !snapshot.hasMeaningfulTrack {
                applySnapshot(merged)
            }
            return
        }

        var enriched = merged
        if enriched.bundleIdentifier == snapshot.bundleIdentifier && enriched.trackKey == snapshot.trackKey {
            enriched.isFavorite = snapshot.isFavorite
            if enriched.volume == 0.5 && snapshot.volume != 0.5 {
                enriched.volume = snapshot.volume
            }
            if enriched.artworkData == nil {
                enriched.artworkData = snapshot.artworkData
                enriched.artworkDigest = snapshot.artworkDigest
            }
        }

        applySnapshot(enriched)
    }

    private func handleNativeSnapshot(_ nativeSnapshot: TrackSnapshot) {
        // 如果 MediaRemote 最近 1.5 秒内刚给出同一活跃源的更丰富实时流，仅补充音量/收藏/封面
        let mrRecentlyActive = Date().timeIntervalSince(lastMediaRemoteEventAt) < 1.5
        if mrRecentlyActive,
           lastMediaRemoteSnapshot.hasMeaningfulTrack,
           lastMediaRemoteSnapshot.bundleIdentifier == nativeSnapshot.bundleIdentifier {
            if snapshot.trackKey == nativeSnapshot.trackKey {
                snapshot.volume = nativeSnapshot.volume
                snapshot.isFavorite = nativeSnapshot.isFavorite
                if snapshot.artworkData == nil, let art = nativeSnapshot.artworkData {
                    var patched = snapshot
                    patched.artworkData = art
                    patched.artworkDigest = nativeSnapshot.artworkDigest
                    applySnapshot(patched)
                }
            }
            return
        }

        // MediaRemote 不可用或未接管该播放器时，由原生控制器完全接管
        if !nativeSnapshot.isPlaying && snapshot.isPlaying && snapshot.bundleIdentifier != nativeSnapshot.bundleIdentifier {
            return
        }
        applySnapshot(nativeSnapshot)
    }

    private func applySnapshot(_ newSnapshot: TrackSnapshot) {
        let oldSnapshot = snapshot
        let trackChanged = newSnapshot.trackKey != oldSnapshot.trackKey && newSnapshot.hasMeaningfulTrack
        let playStateChanged = newSnapshot.isPlaying != oldSnapshot.isPlaying

        // 如果还在乐观 seek 保护期内且外部快照仍带有旧位置，暂时保留乐观时间防止滑块抖动回跳
        var finalSnapshot = newSnapshot
        if let seek = optimisticSeek, Date() <= seek.until, !trackChanged {
            if abs(newSnapshot.elapsedTime - seek.position) > 1.5 {
                finalSnapshot.elapsedTime = PlaybackTimelineCalculator.estimatedPosition(
                    snapshot: newSnapshot,
                    at: Date(),
                    optimisticTarget: seek
                )
                finalSnapshot.snapshotDate = Date()
            } else {
                optimisticSeek = nil
            }
        } else if trackChanged {
            optimisticSeek = nil
        }

        snapshot = finalSnapshot

        if finalSnapshot.isPlaying {
            idleDebounceTask?.cancel()
            idleDebounceTask = nil
            if isPlayerIdle {
                withAnimation(.spring(response: 0.36, dampingFraction: 0.85)) {
                    isPlayerIdle = false
                }
            }
        } else if playStateChanged || !finalSnapshot.hasMeaningfulTrack {
            scheduleIdleTransition()
        }

        updateArtworkIfNeeded(from: finalSnapshot, trackChanged: trackChanged)

        if (trackChanged || (playStateChanged && finalSnapshot.isPlaying)) &&
            finalSnapshot.isPlaying &&
            finalSnapshot.hasMeaningfulTrack &&
            !isExpandedOpen &&
            AppSettings.shared.sneakPeekOnTrackChange {
            triggerSneakPeek(for: finalSnapshot)
        }
    }

    private func updateArtworkIfNeeded(from snap: TrackSnapshot, trackChanged: Bool) {
        if let data = snap.artworkData, let digest = snap.artworkDigest {
            if digest == lastProcessedArtworkDigest && albumArt != nil {
                return
            }

            artworkGraceTask?.cancel()
            artworkGraceTask = nil
            artworkTask?.cancel()

            artworkGeneration &+= 1
            let targetGen = artworkGeneration
            lastProcessedArtworkDigest = digest

            artworkTask = Task.detached(priority: .userInitiated) { [weak self] in
                let processed = ArtworkProcessor.processArtworkData(data, generation: targetGen, digest: digest)
                await MainActor.run {
                    guard let self,
                          self.artworkGeneration == targetGen,
                          let processed else { return }
                    withAnimation(.easeInOut(duration: 0.25)) {
                        self.albumArt = processed.image
                        self.isUsingAppIconFallback = false
                        self.accentColor = Color(nsColor: processed.accentNSColor)
                    }
                }
            }
            return
        }

        // 无封面数据：若歌曲刚切换，等待 300ms 宽限期避免 App 图标闪烁；否则或宽限期过后回退 App 图标
        if trackChanged || albumArt == nil {
            lastProcessedArtworkDigest = nil
            artworkGraceTask?.cancel()
            let bundleID = snap.bundleIdentifier
            artworkGeneration &+= 1
            let targetGen = artworkGeneration

            artworkGraceTask = Task { [weak self] in
                if trackChanged {
                    try? await Task.sleep(for: .milliseconds(300))
                }
                guard !Task.isCancelled, let self, self.artworkGeneration == targetGen else { return }
                let icon = Self.appIcon(for: bundleID)
                withAnimation(.easeInOut(duration: 0.22)) {
                    self.albumArt = icon
                    self.isUsingAppIconFallback = (icon != nil)
                    self.accentColor = Color(white: 0.85)
                }
            }
        }
    }

    private func scheduleIdleTransition() {
        idleDebounceTask?.cancel()
        idleDebounceTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(8))
            guard !Task.isCancelled, let self else { return }
            if !self.snapshot.isPlaying {
                withAnimation(.spring(response: 0.4, dampingFraction: 0.9)) {
                    self.isPlayerIdle = true
                }
            }
        }
    }

    private func triggerSneakPeek(for snap: TrackSnapshot) {
        sneakPeekTask?.cancel()
        let artistPart = snap.artist.isEmpty ? "" : " · \(snap.artist)"
        sneakPeekText = "\(snap.title)\(artistPart)"
        withAnimation(.spring(response: 0.36, dampingFraction: 0.8)) {
            sneakPeekVisible = true
        }
        sneakPeekTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(2.4))
            guard !Task.isCancelled, let self else { return }
            withAnimation(.spring(response: 0.34, dampingFraction: 0.9)) {
                self.sneakPeekVisible = false
            }
        }
    }

    private static func appIcon(for bundleIdentifier: String) -> NSImage? {
        guard !bundleIdentifier.isEmpty,
              let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleIdentifier) else {
            return nil
        }
        return NSWorkspace.shared.icon(forFile: url.path)
    }
}
