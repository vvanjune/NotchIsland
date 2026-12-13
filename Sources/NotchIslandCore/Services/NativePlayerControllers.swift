import AppKit
import Foundation

public enum OSAScriptRunner {
    public static func run(script: String, timeoutSeconds: TimeInterval = 2.0) async -> String? {
        await Task.detached(priority: .userInitiated) {
            let process = Process()
            let outPipe = Pipe()
            process.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
            process.arguments = ["-e", script]
            process.standardOutput = outPipe
            process.standardError = FileHandle.nullDevice

            do {
                try process.run()
            } catch {
                return nil
            }

            let deadline = Date().addingTimeInterval(timeoutSeconds)
            while process.isRunning && Date() < deadline {
                try? await Task.sleep(for: .milliseconds(20))
            }
            if process.isRunning {
                process.terminate()
                return nil
            }

            guard process.terminationStatus == 0 else { return nil }
            let data = outPipe.fileHandleForReading.readDataToEndOfFile()
            return String(data: data, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines)
        }.value
    }
}

@MainActor
public final class NativePlayerControllers {
    public var onSnapshotUpdate: ((TrackSnapshot) -> Void)?
    public var isSourceEnabled: ((String) -> Bool)?

    private var musicObserver: NSObjectProtocol?
    private var spotifyObserver: NSObjectProtocol?
    private var calibrationTask: Task<Void, Never>?
    private var spotifyArtworkTask: Task<Void, Never>?
    private var lastSpotifyArtworkURL: String?
    private var lastSpotifyArtworkData: Data?
    private var lastSpotifyTrackKey: String?
    private var lastAppleMusicTrackKey: String?
    private var lastAppleMusicArtworkData: Data?

    private let musicBundleID = "com.apple.Music"
    private let spotifyBundleID = "com.spotify.client"

    public init() {}

    private func isEnabled(_ bundleID: String) -> Bool {
        isSourceEnabled?(bundleID) ?? true
    }

    public func start() {
        stop()
        let dnc = DistributedNotificationCenter.default()

        musicObserver = dnc.addObserver(
            forName: NSNotification.Name("com.apple.Music.playerInfo"),
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor in
                await self?.pollAppleMusicIfRunning()
            }
        }

        spotifyObserver = dnc.addObserver(
            forName: NSNotification.Name("com.spotify.client.PlaybackStateChanged"),
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor in
                await self?.pollSpotifyIfRunning()
            }
        }

        Task { @MainActor in
            await pollAnyRunningPlayer()
        }

        calibrationTask = Task { [weak self] in
            while !Task.isCancelled {
                guard let self else { return }
                let running = (self.isEnabled(self.musicBundleID) && self.isAppRunning(self.musicBundleID)) ||
                              (self.isEnabled(self.spotifyBundleID) && self.isAppRunning(self.spotifyBundleID))
                try? await Task.sleep(for: .seconds(running ? 6.0 : 15.0))
                guard !Task.isCancelled else { break }
                await self.pollAnyRunningPlayer()
            }
        }
    }

    public func stop() {
        let dnc = DistributedNotificationCenter.default()
        if let musicObserver {
            dnc.removeObserver(musicObserver)
            self.musicObserver = nil
        }
        if let spotifyObserver {
            dnc.removeObserver(spotifyObserver)
            self.spotifyObserver = nil
        }
        calibrationTask?.cancel()
        calibrationTask = nil
        spotifyArtworkTask?.cancel()
        spotifyArtworkTask = nil
    }

    public func isAppRunning(_ bundleID: String) -> Bool {
        !NSRunningApplication.runningApplications(withBundleIdentifier: bundleID).isEmpty
    }

    public func pollAnyRunningPlayer() async {
        if isEnabled(musicBundleID) && isAppRunning(musicBundleID) {
            await pollAppleMusicIfRunning()
        }
        if isEnabled(spotifyBundleID) && isAppRunning(spotifyBundleID) {
            await pollSpotifyIfRunning()
        }
    }

    public func pollAppleMusicIfRunning() async {
        guard isEnabled(musicBundleID), isAppRunning(musicBundleID) else { return }

        let separator = "\u{001F}"
        let script = """
        if application "Music" is running then
            tell application "Music"
                try
                    set isPlay to (player state is playing)
                    if player state is stopped then
                        return "STOPPED"
                    end if
                    set tName to name of current track
                    set tArtist to artist of current track
                    set tAlbum to album of current track
                    set tPos to player position
                    set tDur to duration of current track
                    set tShuf to shuffle enabled
                    set tRep to song repeat
                    set repVal to 1
                    if tRep is one then
                        set repVal to 2
                    else if tRep is all then
                        set repVal to 3
                    end if
                    set tVol to sound volume
                    set tFav to false
                    try
                        set tFav to favorited of current track
                    end try
                    return (isPlay as string) & "\(separator)" & tName & "\(separator)" & tArtist & "\(separator)" & tAlbum & "\(separator)" & (tPos as string) & "\(separator)" & (tDur as string) & "\(separator)" & (tShuf as string) & "\(separator)" & (repVal as string) & "\(separator)" & (tVol as string) & "\(separator)" & (tFav as string)
                on error
                    return "ERR"
                end try
            end tell
        else
            return "NOT_RUNNING"
        end if
        """

        guard let raw = await OSAScriptRunner.run(script: script),
              raw != "ERR", raw != "STOPPED", raw != "NOT_RUNNING" else {
            return
        }

        let parts = raw.components(separatedBy: separator)
        guard parts.count >= 10 else { return }

        let isPlaying = parts[0].lowercased() == "true"
        let title = parts[1]
        let artist = parts[2]
        let album = parts[3]
        let elapsed = Double(parts[4].replacingOccurrences(of: ",", with: ".")) ?? 0
        let duration = Double(parts[5].replacingOccurrences(of: ",", with: ".")) ?? 0
        let isShuffled = parts[6].lowercased() == "true"
        let repeatVal = Int(parts[7]) ?? 1
        let volume = (Double(parts[8]) ?? 50) / 100.0
        let isFav = parts[9].lowercased() == "true"

        let trackKey = "\(musicBundleID)|\(title)|\(artist)|\(album)"
        let artworkData: Data?
        if trackKey == lastAppleMusicTrackKey, let cached = lastAppleMusicArtworkData {
            artworkData = cached
        } else {
            let fetched = await fetchAppleMusicArtworkIfNeeded()
            lastAppleMusicTrackKey = trackKey
            lastAppleMusicArtworkData = fetched
            artworkData = fetched
        }

        let snapshot = TrackSnapshot(
            bundleIdentifier: musicBundleID,
            source: .appleMusic,
            isPlaying: isPlaying,
            title: title,
            artist: artist,
            album: album,
            elapsedTime: PlaybackTimelineCalculator.clampedTime(elapsed, duration: duration),
            duration: PlaybackTimelineCalculator.safeDuration(duration),
            playbackRate: 1.0,
            isShuffled: isShuffled,
            repeatMode: RepeatMode(rawValue: repeatVal) ?? .off,
            snapshotDate: Date(),
            artworkData: artworkData,
            volume: min(max(0, volume), 1),
            isFavorite: isFav
        )

        onSnapshotUpdate?(snapshot)
    }

    private func fetchAppleMusicArtworkIfNeeded() async -> Data? {
        guard isEnabled(musicBundleID), isAppRunning(musicBundleID) else { return nil }
        let tempPath = NSTemporaryDirectory() + "notchisland_applemusic_art.dat"
        let script = """
        if application "Music" is running then
            tell application "Music"
                try
                    set artData to raw data of artwork 1 of current track
                    set fRef to open for access POSIX file "\(tempPath)" with write permission
                    set eof fRef to 0
                    write artData to fRef
                    close access fRef
                    return "OK"
                on error
                    try
                        close access POSIX file "\(tempPath)"
                    end try
                    return "NO_ART"
                end try
            end tell
        end if
        return "NO_ART"
        """

        guard let status = await OSAScriptRunner.run(script: script), status == "OK" else {
            return nil
        }
        return try? Data(contentsOf: URL(fileURLWithPath: tempPath))
    }

    public func pollSpotifyIfRunning() async {
        guard isEnabled(spotifyBundleID), isAppRunning(spotifyBundleID) else { return }

        let separator = "\u{001F}"
        let script = """
        if application "Spotify" is running then
            tell application "Spotify"
                try
                    set isPlay to (player state is playing)
                    if player state is stopped then
                        return "STOPPED"
                    end if
                    set tName to name of current track
                    set tArtist to artist of current track
                    set tAlbum to album of current track
                    set tPos to player position
                    set tDur to (duration of current track) / 1000.0
                    set tShuf to shuffling
                    set tRep to repeating
                    set tVol to sound volume
                    set tArtURL to artwork url of current track
                    return (isPlay as string) & "\(separator)" & tName & "\(separator)" & tArtist & "\(separator)" & tAlbum & "\(separator)" & (tPos as string) & "\(separator)" & (tDur as string) & "\(separator)" & (tShuf as string) & "\(separator)" & (tRep as string) & "\(separator)" & (tVol as string) & "\(separator)" & tArtURL
                on error
                    return "ERR"
                end try
            end tell
        else
            return "NOT_RUNNING"
        end if
        """

        guard let raw = await OSAScriptRunner.run(script: script),
              raw != "ERR", raw != "STOPPED", raw != "NOT_RUNNING" else {
            return
        }

        let parts = raw.components(separatedBy: separator)
        guard parts.count >= 10 else { return }

        let isPlaying = parts[0].lowercased() == "true"
        let title = parts[1]
        let artist = parts[2]
        let album = parts[3]
        let elapsed = Double(parts[4].replacingOccurrences(of: ",", with: ".")) ?? 0
        let duration = Double(parts[5].replacingOccurrences(of: ",", with: ".")) ?? 0
        let isShuffled = parts[6].lowercased() == "true"
        let isRepeating = parts[7].lowercased() == "true"
        let volume = (Double(parts[8]) ?? 50) / 100.0
        let artworkURLString = parts[9]

        let trackKey = "\(spotifyBundleID)|\(title)|\(artist)|\(album)"
        let cachedArt = (artworkURLString == lastSpotifyArtworkURL) ? lastSpotifyArtworkData : nil

        let snapshot = TrackSnapshot(
            bundleIdentifier: spotifyBundleID,
            source: .spotify,
            isPlaying: isPlaying,
            title: title,
            artist: artist,
            album: album,
            elapsedTime: PlaybackTimelineCalculator.clampedTime(elapsed, duration: duration),
            duration: PlaybackTimelineCalculator.safeDuration(duration),
            playbackRate: 1.0,
            isShuffled: isShuffled,
            repeatMode: isRepeating ? .all : .off,
            snapshotDate: Date(),
            artworkData: cachedArt,
            volume: min(max(0, volume), 1),
            isFavorite: false
        )

        lastSpotifyTrackKey = trackKey
        onSnapshotUpdate?(snapshot)

        if !artworkURLString.isEmpty,
           artworkURLString != lastSpotifyArtworkURL,
           let url = URL(string: artworkURLString) {
            spotifyArtworkTask?.cancel()
            spotifyArtworkTask = Task { [weak self] in
                guard let (data, response) = try? await URLSession.shared.data(from: url),
                      let http = response as? HTTPURLResponse,
                      (200..<300).contains(http.statusCode),
                      !data.isEmpty,
                      !Task.isCancelled else { return }

                await MainActor.run {
                    guard let self, self.lastSpotifyTrackKey == trackKey else { return }
                    self.lastSpotifyArtworkURL = artworkURLString
                    self.lastSpotifyArtworkData = data
                    var updated = snapshot
                    updated.artworkData = data
                    updated.artworkDigest = TrackSnapshot.computeDigest(data)
                    self.onSnapshotUpdate?(updated)
                }
            }
        }
    }

    // MARK: - 控制指令（仅在目标应用已运行时执行）

    public func sendNativeCommand(bundleID: String, appleScriptCommand: String) async -> Bool {
        guard isAppRunning(bundleID) else { return false }
        let appName = bundleID == spotifyBundleID ? "Spotify" : "Music"
        let script = """
        if application "\(appName)" is running then
            tell application "\(appName)" to \(appleScriptCommand)
            return "OK"
        end if
        return "NO"
        """
        let res = await OSAScriptRunner.run(script: script)
        return res == "OK"
    }

    public func toggleFavoriteAppleMusic(newValue: Bool) async {
        guard isAppRunning(musicBundleID) else { return }
        let script = """
        if application "Music" is running then
            tell application "Music"
                try
                    set favorited of current track to \(newValue ? "true" : "false")
                end try
            end tell
        end if
        """
        _ = await OSAScriptRunner.run(script: script)
        try? await Task.sleep(for: .milliseconds(120))
        await pollAppleMusicIfRunning()
    }
}
