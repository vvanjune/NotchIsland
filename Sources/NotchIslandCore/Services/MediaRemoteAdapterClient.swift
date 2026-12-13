import Foundation

public final class MediaRemoteAdapterClient: @unchecked Sendable {
    public enum Command: Int, Sendable {
        case play = 0
        case pause = 1
        case togglePlayPause = 2
        case nextTrack = 4
        case previousTrack = 5
    }

    private struct AdapterResources {
        let scriptURL: URL
        let frameworkURL: URL
    }

    private let lock = NSLock()
    private var streamProcess: Process?
    private var readerTask: Task<Void, Never>?
    private var continuation: AsyncStream<NowPlayingAdapterMessage>.Continuation?
    private var session: UUID?
    private var restartAttempt = 0
    private let maxRestartAttempts = 3

    private let mrSendCommand: (@convention(c) (Int, AnyObject?) -> Void)?
    private let mrSetElapsedTime: (@convention(c) (Double) -> Void)?
    private let mrSetShuffleMode: (@convention(c) (Int) -> Void)?
    private let mrSetRepeatMode: (@convention(c) (Int) -> Void)?

    public init() {
        if let bundle = CFBundleCreate(
            kCFAllocatorDefault,
            NSURL(fileURLWithPath: "/System/Library/PrivateFrameworks/MediaRemote.framework")
        ) {
            mrSendCommand = CFBundleGetFunctionPointerForName(bundle, "MRMediaRemoteSendCommand" as CFString)
                .map { unsafeBitCast($0, to: (@convention(c) (Int, AnyObject?) -> Void).self) }
            mrSetElapsedTime = CFBundleGetFunctionPointerForName(bundle, "MRMediaRemoteSetElapsedTime" as CFString)
                .map { unsafeBitCast($0, to: (@convention(c) (Double) -> Void).self) }
            mrSetShuffleMode = CFBundleGetFunctionPointerForName(bundle, "MRMediaRemoteSetShuffleMode" as CFString)
                .map { unsafeBitCast($0, to: (@convention(c) (Int) -> Void).self) }
            mrSetRepeatMode = CFBundleGetFunctionPointerForName(bundle, "MRMediaRemoteSetRepeatMode" as CFString)
                .map { unsafeBitCast($0, to: (@convention(c) (Int) -> Void).self) }
        } else {
            mrSendCommand = nil
            mrSetElapsedTime = nil
            mrSetShuffleMode = nil
            mrSetRepeatMode = nil
        }
    }

    deinit {
        stop()
    }

    public func startStream() -> AsyncStream<NowPlayingAdapterMessage> {
        stop()

        lock.lock()
        let id = UUID()
        session = id
        restartAttempt = 0
        lock.unlock()

        return AsyncStream { [weak self] continuation in
            guard let self else {
                continuation.finish()
                return
            }
            self.lock.lock()
            guard self.session == id else {
                self.lock.unlock()
                continuation.finish()
                return
            }
            self.continuation = continuation
            self.lock.unlock()

            continuation.onTermination = { [weak self] _ in
                self?.stop(sessionID: id)
            }

            self.launchStreamLoop(id: id)
        }
    }

    public func stop() {
        stop(sessionID: nil)
    }

    private func stop(sessionID: UUID?) {
        lock.lock()
        guard sessionID == nil || sessionID == session else {
            lock.unlock()
            return
        }
        session = nil
        let task = readerTask
        readerTask = nil
        let process = streamProcess
        streamProcess = nil
        let cont = continuation
        continuation = nil
        lock.unlock()

        task?.cancel()
        if let process, process.isRunning {
            process.terminate()
        }
        cont?.finish()
    }

    public func restart() -> AsyncStream<NowPlayingAdapterMessage> {
        startStream()
    }

    public func sendCommand(_ command: Command) {
        if let mrSendCommand {
            mrSendCommand(command.rawValue, nil)
            return
        }
        runAdapterCommand(arguments: ["send", "\(command.rawValue)"])
    }

    public func seek(to seconds: TimeInterval) {
        let clamped = max(0, seconds)
        if let mrSetElapsedTime {
            mrSetElapsedTime(clamped)
            return
        }
        let micros = Int64(clamped * 1_000_000)
        runAdapterCommand(arguments: ["seek", "\(micros)"])
    }

    public func setShuffle(enabled: Bool) {
        let mode = enabled ? 3 : 1
        if let mrSetShuffleMode {
            mrSetShuffleMode(mode)
            return
        }
        runAdapterCommand(arguments: ["shuffle", "\(mode)"])
    }

    public func setRepeat(_ mode: RepeatMode) {
        if let mrSetRepeatMode {
            mrSetRepeatMode(mode.rawValue)
            return
        }
        runAdapterCommand(arguments: ["repeat", "\(mode.rawValue)"])
    }

    private func launchStreamLoop(id: UUID) {
        guard let resources = locateAdapterResources() else {
            stop(sessionID: id)
            return
        }

        let task = Task.detached(priority: .utility) { [weak self] in
            guard let self else { return }

            while !Task.isCancelled {
                let shouldStop: Bool = self.withLock { self.session != id }
                if shouldStop { break }

                let process = Process()
                let pipe = Pipe()
                process.executableURL = URL(fileURLWithPath: "/usr/bin/perl")
                process.arguments = [
                    resources.scriptURL.path,
                    resources.frameworkURL.path,
                    "stream",
                    "--micros",
                    "--debounce=80"
                ]
                // EOF on this pipe also covers crashes and forced termination.
                process.standardInput = Pipe()
                process.environment = ProcessInfo.processInfo.environment.merging(
                    ["NOTCH_STREAM_GUARD": "1"]) { _, new in new }
                process.standardOutput = pipe
                process.standardError = FileHandle.nullDevice

                do {
                    try process.run()
                } catch {
                    break
                }

                let current = self.withLock {
                    guard self.session == id else { return false }
                    self.streamProcess = process
                    return true
                }
                if !current {
                    if process.isRunning { process.terminate() }
                    break
                }

                var parser = JSONLinesStreamParser()
                let readHandle = pipe.fileHandleForReading
                let decoder = JSONDecoder()

                while !Task.isCancelled {
                    let chunk = readHandle.availableData
                    if chunk.isEmpty {
                        break
                    }
                    let lines = parser.append(chunk)
                    for lineData in lines {
                        if let message = try? decoder.decode(NowPlayingAdapterMessage.self, from: lineData) {
                            let cont: AsyncStream<NowPlayingAdapterMessage>.Continuation? = self.withLock {
                                guard self.session == id else { return nil }
                                self.restartAttempt = 0
                                return self.continuation
                            }
                            cont?.yield(message)
                        }
                    }
                }

                try? readHandle.close()
                if process.isRunning {
                    process.terminate()
                }
                process.waitUntilExit()

                let canRestart: (allowed: Bool, delaySeconds: Double) = self.withLock {
                    guard self.session == id else { return (false, 0) }
                    self.streamProcess = nil
                    guard self.restartAttempt < self.maxRestartAttempts else {
                        return (false, 0)
                    }
                    self.restartAttempt += 1
                    let delays = [0.5, 1.5, 3.0]
                    let delay = delays[min(self.restartAttempt - 1, delays.count - 1)]
                    return (true, delay)
                }

                if !canRestart.allowed {
                    break
                }

                try? await Task.sleep(for: .seconds(canRestart.delaySeconds))
            }
        }

        lock.lock()
        guard session == id else {
            lock.unlock()
            task.cancel()
            return
        }
        readerTask = task
        lock.unlock()
    }

    private func runAdapterCommand(arguments: [String]) {
        guard let resources = locateAdapterResources() else { return }
        Task.detached(priority: .userInitiated) {
            let process = Process()
            process.executableURL = URL(fileURLWithPath: "/usr/bin/perl")
            process.arguments = [resources.scriptURL.path, resources.frameworkURL.path] + arguments
            process.standardOutput = FileHandle.nullDevice
            process.standardError = FileHandle.nullDevice
            do { try process.run() } catch { return }
            for _ in 0..<30 {
                guard process.isRunning else { return }
                try? await Task.sleep(for: .milliseconds(100))
            }
            if process.isRunning { process.terminate() }
        }
    }

    private func locateAdapterResources() -> AdapterResources? {
        let fm = FileManager.default
        var candidateRoots: [URL] = []

        if let resourceURL = Bundle.main.resourceURL {
            candidateRoots.append(resourceURL.appendingPathComponent("MediaRemote"))
            candidateRoots.append(resourceURL)
        }
        if let frameworksURL = Bundle.main.privateFrameworksURL {
            // .app 打包模式：script 在 Resources/MediaRemote，framework 在 Contents/Frameworks
            if let resourceURL = Bundle.main.resourceURL {
                let script = resourceURL.appendingPathComponent("MediaRemote/mediaremote-adapter.pl")
                let fw = frameworksURL.appendingPathComponent("MediaRemoteAdapter.framework")
                if fm.fileExists(atPath: script.path) && fm.fileExists(atPath: fw.path) {
                    return AdapterResources(scriptURL: script, frameworkURL: fw)
                }
            }
        }

        // 开发模式兜底：向上查找工程目录中的 Resources/MediaRemote
        let exeDir = Bundle.main.bundleURL.deletingLastPathComponent()
        let cwd = URL(fileURLWithPath: fm.currentDirectoryPath)
        for base in [exeDir, cwd, cwd.appendingPathComponent("NotchIsland")] {
            candidateRoots.append(base.appendingPathComponent("Resources/MediaRemote"))
        }

        // 编译期源文件路径兜底
        let sourceDir = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent() // Services
            .deletingLastPathComponent() // NotchIslandCore
            .deletingLastPathComponent() // Sources
            .deletingLastPathComponent() // NotchIsland
        candidateRoots.append(sourceDir.appendingPathComponent("Resources/MediaRemote"))

        for root in candidateRoots {
            let script = root.appendingPathComponent("mediaremote-adapter.pl")
            let framework = root.appendingPathComponent("MediaRemoteAdapter.framework")
            if fm.fileExists(atPath: script.path) && fm.fileExists(atPath: framework.path) {
                return AdapterResources(scriptURL: script, frameworkURL: framework)
            }
        }

        return nil
    }

    private func withLock<T>(_ body: () -> T) -> T {
        lock.lock()
        defer { lock.unlock() }
        return body()
    }
}
